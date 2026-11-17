const {onCall,HttpsError} = require('firebase-functions/v2/https');
const {initializeApp} = require('firebase-admin/app');
const {getAuth} = require('firebase-admin/auth');
const {getFirestore,FieldValue} = require('firebase-admin/firestore');
const crypto = require('node:crypto');
initializeApp();
const db = getFirestore();
const callable = {region:'us-central1',enforceAppCheck:true};
function internalEmail(username) { return `u-${crypto.createHash('sha256').update(username).digest('hex').slice(0,40)}@login.example.com`; }
function bad(code,msg) { throw new HttpsError(code,msg); }
function ids(u) { return Array.isArray(u.branch_ids) ? u.branch_ids : (u.id_branches||[]).map(x=>x.id); }
async function actorOf(req) {
  if(!req.auth) bad('unauthenticated','Inicia sesión.');
  const claim=req.auth.token.userDocId;
  if(typeof claim!=='string'||!claim) bad('permission-denied','Perfil inválido.');
  const doc=await db.collection('users').doc(claim).get();
  if(!doc.exists) bad('permission-denied','Perfil inexistente.');
  const u=doc.data();
  if(u.authUid!==req.auth.uid||u.status!==true||u.mustChangePassword===true) bad('permission-denied','Usuario sin acceso.');
  return {id:doc.id,uid:req.auth.uid,...u};
}
function validEmail(v) { return typeof v==='string' && v.length<=254 && /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v); }
function passwordOk(p) {return typeof p==='string'&&p.length>=8&&p.length<=128&&/[a-z]/.test(p)&&/[A-Z]/.test(p)&&/[0-9]/.test(p)&&/[^A-Za-z0-9]/.test(p)&&!/[\s]/.test(p);}
exports.registrarUsuario=onCall(callable,async req=>{
  const a=await actorOf(req);
  if(!['Administrador','Supervisor'].includes(a.role)) bad('permission-denied','Sin permiso.');
  const d=req.data||{};
  const name=String(d.name||'').trim(),lastName=String(d.lastName||'').trim();
  const userName=String(d.userName||'').trim().toLowerCase();
  const email=String(d.email||'').trim().toLowerCase();
  const phone=String(d.phoneNumber||'').trim();
  const role=String(d.role||'').trim(),branches=d.branchIds;
  if(!name||!lastName||name.length>120||lastName.length>120||!/^[a-z0-9._-]{3,60}$/.test(userName)||!validEmail(email)||!/^\d{10}$/.test(phone)||!passwordOk(d.password)||!['Administrador','Supervisor','Empleado'].includes(role)||!Array.isArray(branches)||branches.some(x=>typeof x!=='string'||!x)||new Set(branches).size!==branches.length) bad('invalid-argument','Datos inválidos.');
  if(a.role==='Supervisor'&&role!=='Empleado') bad('permission-denied','El supervisor solo registra empleados.');
  if((role==='Administrador'&&branches.length!==0)||(role==='Supervisor'&&branches.length<1)||(role==='Empleado'&&branches.length!==1)) bad('invalid-argument','Sucursales inválidas.');
  if(a.role==='Supervisor'&&!branches.every(x=>ids(a).includes(x))) bad('permission-denied','Sucursal no autorizada.');
  const refs=branches.map(id=>db.collection('branches').doc(id));
  const branchDocs=await Promise.all(refs.map(r=>r.get()));
  if(branchDocs.some(x=>!x.exists||x.data().branch_status!==true)) bad('failed-precondition','Sucursal inactiva o inexistente.');
  // Reserva atómica del username para impedir altas concurrentes duplicadas.
  const key=db.collection('usernames').doc(userName);
  const profileRef=db.collection('users').doc();
  await db.runTransaction(async tx=>{
    const old=await tx.get(key);
    if(old.exists) bad('already-exists','El usuario ya existe.');
    tx.create(key,{userDocId:profileRef.id,createdAt:FieldValue.serverTimestamp()});
  });
  let created;
  try {
    created=await getAuth().createUser({email,password:d.password,disabled:false});
    await profileRef.set({authUid:created.uid,name,lastName,userName,email,phone_number:phone,
      role,status:true,mustChangePassword:false,id_branches:refs,branch_ids:branches,
      createdAt:FieldValue.serverTimestamp(),createdBy:a.uid});
    await getAuth().setCustomUserClaims(created.uid,{userDocId:profileRef.id});
    return {uid:created.uid,userDocId:profileRef.id};
  } catch(e) {
    if(created) { try {await getAuth().deleteUser(created.uid);} catch(_){} }
    try {await profileRef.delete();await key.delete();} catch(_){}
    if(e.code==='auth/email-already-exists') bad('already-exists','El correo ya está registrado.');
    if(e instanceof HttpsError) throw e;
    bad('internal','No se pudo registrar el usuario.');
  }
});
// Esta función permite login con username pero revela el correo de autenticación
// a quien conoce el username. Requiere App Check y controles de abuso adicionales
// (por ejemplo rate limiting en Cloud Armor) antes de producción.
exports.resolverCorreoLogin=onCall(callable,async req=>{
  const name=String(req.data?.userName||'').trim().toLowerCase();
  if(!/^[a-z0-9._-]{3,60}$/.test(name)) return {email:''};
  const key=await db.collection('usernames').doc(name).get();
  let doc;
  if(key.exists) doc=await db.collection('users').doc(key.data().userDocId).get();
  else {
    const q=await db.collection('users').where('userName','==',name).limit(2).get();
    if(q.size!==1) return {email:''};
    doc=q.docs[0];
  }
  if(!doc||!doc.exists) return {email:''};
  const u=doc.data();
  if(u.status!==true) return {email:''};
  // Compatibilidad con cuentas anteriores que aún no migraron.
  const auth=await getAuth().getUser(u.authUid);
  return {email:auth.email||internalEmail(name)};
});
exports.actualizarCorreoUsuario=onCall(callable,async req=>{
  const a=await actorOf(req);
  const id=String(req.data?.userDocId||''),email=String(req.data?.email||'').trim().toLowerCase();
  if(!id||!validEmail(email)) bad('invalid-argument','Correo inválido.');
  const doc=await db.collection('users').doc(id).get();
  if(!doc.exists) bad('not-found','Usuario no encontrado.');
  const u=doc.data();
  const self=a.id===id;
  const supervisor=a.role==='Supervisor'&&u.role==='Empleado'&&ids(u).length===1&&ids(u).every(x=>ids(a).includes(x));
  if(!self&&a.role!=='Administrador'&&!supervisor) bad('permission-denied','Sin permiso.');
  // Actualizar primero Auth; Firestore solo si Auth aceptó el correo.
  await getAuth().updateUser(u.authUid,{email});
  await doc.ref.update({email,emailUpdatedAt:FieldValue.serverTimestamp()});
  return {ok:true};
});

exports.confirmarCambioPassword=onCall(callable,async req=>{
  const a=await actorOfForForced(req);
  if(!a.mustChangePassword) return {ok:true};
  const password=req.data?.newPassword;
  if(!passwordOk(password)) bad('invalid-argument','Contraseña inválida.');
  await getAuth().updateUser(a.uid,{password});
  await db.collection('users').doc(a.id).update({mustChangePassword:false});
  await getAuth().revokeRefreshTokens(a.uid);
  return {ok:true};
});
async function actorOfForForced(req){
  if(!req.auth) bad('unauthenticated','Inicia sesión.');
  const id=req.auth.token.userDocId;
  if(typeof id!=='string'||!id) bad('permission-denied','Perfil inválido.');
  const doc=await db.collection('users').doc(id).get();
  if(!doc.exists||doc.data().authUid!==req.auth.uid) bad('permission-denied','Perfil inválido.');
  return {id,uid:req.auth.uid,...doc.data()};
}
