'use strict';
const admin = require('firebase-admin');
const fs = require('node:fs');
const crypto = require('node:crypto');
const readline = require('node:readline/promises');
const { stdin, stdout } = require('node:process');
const PROJECT_ID = 'punto-de-venta-7856d';
const file = process.env.GOOGLE_APPLICATION_CREDENTIALS;
if (!file || !fs.existsSync(file)) throw Error('Configura GOOGLE_APPLICATION_CREDENTIALS.');
const serviceAccount = JSON.parse(fs.readFileSync(file, 'utf8'));
if (serviceAccount.project_id !== PROJECT_ID) throw Error('Proyecto Firebase incorrecto.');
admin.initializeApp({credential: admin.credential.cert(serviceAccount), projectId: PROJECT_ID});
const db = admin.firestore();
const auth = admin.auth();
const requests = db.collection('user_registration_requests');
const users = db.collection('users');
const normalize = v => String(v || '').trim().toLowerCase();
const emailFor = username => 'u-' + crypto.createHash('sha256').update(username).digest('hex').slice(0,40) + '@login.example.com';
const newPassword = () => 'A' + crypto.randomBytes(16).toString('base64url') + 'z9';

async function validate(doc) {
  const r = doc.data();
  if (r.status !== 'pending') throw Error('La solicitud no está pendiente.');
  if (!['Administrador','Supervisor','Empleado'].includes(r.role)) throw Error('Rol inválido.');
  if (!/^[a-z0-9._-]{3,60}$/.test(r.userName) || normalize(r.userName) !== r.userName) throw Error('Usuario inválido.');
  if (!r.name?.trim() || !r.lastName?.trim()) throw Error('Nombre incompleto.');
  if (!Array.isArray(r.branch_ids) || !Array.isArray(r.id_branches)) throw Error('Sucursales inválidas.');
  if (new Set(r.branch_ids).size !== r.branch_ids.length || r.branch_ids.length !== r.id_branches.length) throw Error('Sucursales repetidas/inconsistentes.');
  if ((r.role === 'Empleado' && r.branch_ids.length !== 1) ||
      (r.role === 'Supervisor' && r.branch_ids.length < 1) ||
      (r.role === 'Administrador' && r.branch_ids.length !== 0)) throw Error('Sucursales incompatibles con rol.');
  for (let i = 0; i < r.branch_ids.length; i++) {
    const id = r.branch_ids[i];
    const ref = r.id_branches[i];
    if (typeof id !== 'string' || !id || !ref || ref.path !== `branches/${id}`) throw Error('Referencias de sucursales no coinciden.');
    const branch = await db.collection('branches').doc(id).get();
    if (!branch.exists || branch.data().branch_status !== true) throw Error(`Sucursal no activa: ${id}`);
  }
  if (typeof r.requestedByUid !== 'string' || typeof r.requestedByUserDocId !== 'string') throw Error('Solicitante inválido.');
  const requester = await users.doc(r.requestedByUserDocId).get();
  if (!requester.exists) throw Error('Solicitante sin perfil.');
  const actor = requester.data();
  if (actor.authUid !== r.requestedByUid || actor.status !== true || actor.mustChangePassword === true) throw Error('Solicitante no autorizado.');
  const authActor = await auth.getUser(r.requestedByUid);
  if (authActor.disabled || authActor.customClaims?.userDocId !== requester.id) throw Error('Identidad de solicitante no vinculada.');
  if (actor.role !== r.requestedByRole) throw Error('El rol del solicitante cambió.');
  if (actor.role !== 'Administrador' && actor.role !== 'Supervisor') throw Error('Solicitante sin permisos.');
  if (actor.role === 'Supervisor' && (r.role !== 'Empleado' || !r.branch_ids.every(id => (actor.branch_ids || []).includes(id)))) throw Error('Supervisor sin autorización para esta solicitud.');
  const duplicate = await users.where('userName', '==', r.userName).limit(1).get();
  if (!duplicate.empty) throw Error('Nombre de usuario ya registrado.');
  return r;
}
async function list() {
  const snap = await requests.where('status', '==', 'pending').get();
  if (snap.empty) { console.log('No hay solicitudes pendientes.'); return; }
  for (const d of snap.docs) {
    const r = d.data();
    console.log(`${d.id} | ${r.userName} | ${r.name} ${r.lastName} | ${r.role} | ${(r.branch_ids || []).join(',')}`);
  }
}
async function approve(id) {
  const ref = requests.doc(id);
  const doc = await ref.get();
  if (!doc.exists) throw Error('Solicitud inexistente.');
  const r = await validate(doc);
  console.log(`Solicitud: ${id}\nUsuario: ${r.userName}\nNombre: ${r.name} ${r.lastName}\nRol: ${r.role}\nSucursales: ${r.branch_ids.join(', ') || '(ninguna)'}`);
  const rl = readline.createInterface({input: stdin, output: stdout});
  const response = await rl.question('Escribe APROBAR para continuar: ');
  rl.close();
  if (response !== 'APROBAR') { console.log('Cancelado.'); return; }
  // Reserve the request before creating external Auth resources.
  await db.runTransaction(async tx => {
    const latest = await tx.get(ref);
    if (!latest.exists || latest.data().status !== 'pending') throw Error('Solicitud ya procesada.');
    tx.update(ref, {status:'processing', processingAt:admin.firestore.FieldValue.serverTimestamp()});
  });
  const email = emailFor(r.userName);
  const password = newPassword();
  let uid;
  try {
    const account = await auth.createUser({email, password, disabled: true});
    uid = account.uid;
    await users.doc(uid).create({
      authUid:uid, name:r.name.trim(), lastName:r.lastName.trim(), userName:r.userName,
      phone_number:'', role:r.role, status:true, mustChangePassword:true,
      id_branches:r.id_branches, branch_ids:r.branch_ids,
      createdAt:admin.firestore.FieldValue.serverTimestamp(), createdBy:r.requestedByUid,
    });
    await auth.setCustomUserClaims(uid, {userDocId:uid});
    await auth.updateUser(uid, {disabled:false});
    await ref.update({status:'approved', approvedAt:admin.firestore.FieldValue.serverTimestamp(), createdAuthUid:uid});
    console.log('\nAPROBADO. Entrega esta contraseña temporal por un canal privado:');
    console.log(`Usuario: ${r.userName}\nContraseña temporal: ${password}`);
    console.log('El usuario debe cambiarla al iniciar sesión. No guardes esta salida en registros públicos.');
  } catch (err) {
    console.error('ERROR durante la aprobación:', err.message);
    console.error('Solicitud en estado processing; revisar manualmente antes de reintentar.');
    if (uid) console.error('UID de cuenta parcialmente creada:', uid);
    process.exitCode = 1;
  }
}
(async () => {
  const [action, id, ...extra] = process.argv.slice(2);
  if (extra.length || !['listar','aprobar'].includes(action) || (action === 'aprobar' && !id) || (action === 'listar' && id)) {
    throw Error('Uso: node aprobar_usuarios.js listar | node aprobar_usuarios.js aprobar ID_SOLICITUD');
  }
  if (action === 'listar') await list(); else await approve(id);
})().catch(e => {console.error('ERROR:', e.message); process.exitCode = 1;});
