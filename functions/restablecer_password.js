'use strict';

// Herramienta LOCAL de administración.
// No debe ejecutarse desde Flutter ni publicarse en el cliente.
// IMPORTANTE: no importes este archivo desde index.js (ejecuta main() al cargarse).
//
// Uso:
//   node restablecer_password.js USUARIO
//   node restablecer_password.js restablecer USUARIO
//   node restablecer_password.js finalizar USUARIO   (solo como respaldo manual)

const admin = require('firebase-admin');
const readline = require('node:readline');
const fs = require('node:fs');
const crypto = require('node:crypto');

const PROJECT_ID = 'punto-de-venta-7856d';

function iniciarFirebase() {
  const file = process.env.GOOGLE_APPLICATION_CREDENTIALS;

  if (!file || !fs.existsSync(file)) {
    throw new Error(
      'Configura GOOGLE_APPLICATION_CREDENTIALS con la ruta al JSON de cuenta de servicio.'
    );
  }

  const serviceAccount = JSON.parse(fs.readFileSync(file, 'utf8'));

  if (serviceAccount.project_id !== PROJECT_ID) {
    throw new Error('La cuenta de servicio pertenece a otro proyecto.');
  }

  admin.initializeApp({
    credential: admin.credential.cert(serviceAccount),
    projectId: PROJECT_ID,
  });
}

async function preguntar(mensaje) {
  const rl = readline.createInterface({
    input: process.stdin,
    output: process.stdout,
  });

  try {
    return await new Promise((resolve) => {
      rl.question(mensaje, resolve);
    });
  } finally {
    rl.close();
  }
}

// Contraseña temporal aleatoria: nadie la elige.
// Cumple las reglas del sistema (8+ caracteres, mayúscula, minúscula,
// número, sin espacios y sin secuencias de números consecutivos).
function generarTemporal() {
  const may = 'ABCDEFGHJKLMNPQRSTUVWXYZ';
  const min = 'abcdefghijkmnpqrstuvwxyz';
  const num = '2468'; // sin dígitos consecutivos entre sí al repetirse mal
  const pick = (s) => s[crypto.randomInt(s.length)];

  for (;;) {
    const c = [
      pick(may), pick(may), pick(may),
      pick(min), pick(min), pick(min), pick(min), pick(min),
      pick(num), pick(num),
    ];

    for (let i = c.length - 1; i > 0; i--) {
      const j = crypto.randomInt(i + 1);
      [c[i], c[j]] = [c[j], c[i]];
    }

    const texto = c.join('');

    // Evita 3 números consecutivos (123, 321) y letras repetidas 3 veces.
    if (!/(\d)\1\1/.test(texto) && !/([A-Za-z])\1\1/.test(texto)) {
      return texto;
    }
  }
}

async function buscarCuenta(username) {
  const db = admin.firestore();

  const snap = await db
    .collection('users')
    .where('userName', '==', username)
    .limit(2)
    .get();

  if (snap.empty) {
    throw new Error('No se encontró ese usuario en Firestore.');
  }

  if (snap.size !== 1) {
    throw new Error('Hay nombres de usuario duplicados. Operación cancelada.');
  }

  const doc = snap.docs[0];
  const data = doc.data();

  if (!['Empleado', 'Supervisor'].includes(data.role)) {
    throw new Error('Solo se admiten cuentas Empleado o Supervisor.');
  }

  if (typeof data.authUid !== 'string' || !data.authUid.trim()) {
    throw new Error('El perfil no tiene authUid válido.');
  }

  const authUser = await admin.auth().getUser(data.authUid);

  if (authUser.disabled) {
    throw new Error(
      'La cuenta está deshabilitada en Firebase Authentication.'
    );
  }

  // Verificar que el usuario de Authentication
  // esté vinculado al documento correcto.
  const userDocId = authUser.customClaims?.userDocId;

  if (userDocId !== doc.id) {
    throw new Error(
      'El claim userDocId no coincide con el perfil. ' +
      'Revisa la vinculación antes de continuar.'
    );
  }

  console.log('');
  console.log('Cuenta encontrada:');
  console.log(`Nombre: ${data.name || ''} ${data.lastName || ''}`);
  console.log(`Usuario: ${username}`);
  console.log(`Rol: ${data.role}`);
  console.log(`UID: ${authUser.uid}`);
  console.log(
    `Cambio pendiente: ${data.mustChangePassword === true ? 'Sí' : 'No'}`
  );
  console.log('');

  return { doc, data, authUser };
}

async function restablecer(cuenta) {
  const { doc, data, authUser } = cuenta;

  // Si el usuario perdió la contraseña temporal, se puede generar otra:
  // la anterior deja de servir porque se reemplaza y se revocan los tokens.
  if (data.mustChangePassword === true) {
    console.log(
      'Esta cuenta ya tenía un cambio pendiente. Se generará una NUEVA ' +
      'contraseña temporal y la anterior dejará de funcionar.'
    );
    console.log('');
  }

  const confirmacion = await preguntar(
    'Escribe CONFIRMAR para restablecer esta cuenta: '
  );

  if (confirmacion !== 'CONFIRMAR') {
    console.log('Cancelado.');
    return;
  }

  const password = generarTemporal();

  // Bloquear acceso a datos operativos ANTES
  // de cambiar la contraseña en Authentication.
  await doc.ref.update({
    mustChangePassword: true,
    passwordResetRequestedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  console.log('Cambio obligatorio activado en Firestore.');

  try {
    await admin.auth().updateUser(authUser.uid, { password });
    await admin.auth().revokeRefreshTokens(authUser.uid);
  } catch (error) {
    throw new Error(
      'La cuenta permanece marcada con cambio obligatorio. ' +
      'Comprueba el estado de Authentication antes de reintentar. ' +
      'Detalle: ' + error.message
    );
  }

  console.log('');
  console.log('Contraseña temporal establecida correctamente.');
  console.log('Se revocaron los tokens de actualización.');
  console.log('');
  console.log(`CONTRASEÑA TEMPORAL: ${password}`);
  console.log('Anótala ahora: no se volverá a mostrar.');
  console.log('');

  // Se guarda la huella de la contraseña temporal en una colección que
  // el cliente no puede leer. La función confirmarCambioPassword la usa
  // para comprobar que el usuario realmente cambió su contraseña.
  try {
    const actualizado = await admin.auth().getUser(authUser.uid);

    await admin
      .firestore()
      .collection('password_resets')
      .doc(authUser.uid)
      .set({
        hash: actualizado.passwordHash || null,
        createdAt: admin.firestore.FieldValue.serverTimestamp(),
      });

    console.log(
      'El usuario deberá iniciar sesión y cambiar su contraseña. ' +
      'Quedará habilitado automáticamente al hacerlo.'
    );
  } catch (error) {
    console.warn(
      'AVISO: no se pudo guardar la verificación automática (' +
      error.message + ').'
    );
    console.warn(
      'Cuando el usuario cambie su contraseña, ejecuta: ' +
      'node restablecer_password.js finalizar ' + data.userName
    );
  }
}

// Respaldo manual: habilita la cuenta sin verificación automática.
async function finalizar(cuenta) {
  const { doc, data } = cuenta;

  if (data.mustChangePassword !== true) {
    throw new Error('Esta cuenta no tiene un cambio obligatorio pendiente.');
  }

  console.log(
    'ATENCIÓN: Firebase Admin SDK no confirma por sí solo ' +
    'que el usuario haya cambiado la contraseña temporal.'
  );

  console.log(
    'Finaliza únicamente después de verificar el cambio ' +
    'mediante el procedimiento administrativo.'
  );

  const confirmacion = await preguntar(
    'Escribe FINALIZAR para habilitar la cuenta: '
  );

  if (confirmacion !== 'FINALIZAR') {
    console.log('Cancelado.');
    return;
  }

  await doc.ref.update({
    mustChangePassword: false,
    passwordResetCompletedAt: admin.firestore.FieldValue.serverTimestamp(),
  });

  await admin
    .firestore()
    .collection('password_resets')
    .doc(data.authUid)
    .delete();

  console.log('');
  console.log('Cambio obligatorio finalizado.');
  console.log('El usuario puede iniciar sesión normalmente.');
}

async function main() {
  const args = process.argv.slice(2);

  let accion;
  let username;

  // Compatible con el comando anterior:
  // node restablecer_password.js usuario
  if (args.length === 1) {
    accion = 'restablecer';
    username = args[0];
  } else if (args.length === 2) {
    accion = args[0];
    username = args[1];
  } else {
    throw new Error(
      'Uso:\n' +
      'node restablecer_password.js USUARIO\n' +
      'node restablecer_password.js restablecer USUARIO\n' +
      'node restablecer_password.js finalizar USUARIO'
    );
  }

  username = username?.trim().toLowerCase();

  if (!username || !['restablecer', 'finalizar'].includes(accion)) {
    throw new Error('Acción o nombre de usuario no válido.');
  }

  iniciarFirebase();

  const cuenta = await buscarCuenta(username);

  if (accion === 'restablecer') {
    await restablecer(cuenta);
  } else {
    await finalizar(cuenta);
  }
}

main().catch((error) => {
  console.error('ERROR:', error.message);
  process.exitCode = 1;
});