'use strict';

// Servidor LOCAL de recuperación de contraseña por correo.
// No importar desde index.js ni publicar en el cliente.

const admin = require('firebase-admin');
const express = require('express');
const cors = require('cors');
const nodemailer = require('nodemailer');
const fs = require('node:fs');

const PROJECT_ID = 'punto-de-venta-7856d';
const PORT = 3000;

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

const { GMAIL_USER, GMAIL_PASS } = process.env;
if (!GMAIL_USER || !GMAIL_PASS) {
  throw new Error('Configura GMAIL_USER y GMAIL_PASS (contraseña de aplicación).');
}

iniciarFirebase();

const transporter = nodemailer.createTransport({
  service: 'gmail',
  auth: { user: GMAIL_USER, pass: GMAIL_PASS },
  connectionTimeout: 15000,
  greetingTimeout: 15000,
  socketTimeout: 20000,
});

// Comprueba al arrancar que Gmail acepta las credenciales.
transporter.verify((err) => {
  if (err) {
    console.error('GMAIL NO CONECTA:', err.message);
  } else {
    console.log('Gmail conectado correctamente.');
  }
});

const esc = (s) =>
  String(s ?? '').replace(/[&<>"']/g, (c) =>
    ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

// Límite simple: una solicitud por correo cada 60 segundos.
const ultimos = new Map();

async function enviarRecuperacion(email) {
  const snap = await admin
    .firestore()
    .collection('users')
    .where('email', '==', email)
    .where('status', '==', true)
    .limit(5)
    .get();

  console.log('Usuarios encontrados:', snap.size);
  if (snap.empty) return;

  const cuentas = [];

  for (const doc of snap.docs) {
    const data = doc.data();

    if (typeof data.authUid !== 'string' || !data.authUid.trim()) {
      console.log('Cuenta omitida (sin authUid):', doc.id);
      continue;
    }

    try {
      const authUser = await admin.auth().getUser(data.authUid);
      if (authUser.disabled) {
        console.log('Cuenta omitida (deshabilitada):', doc.id);
        continue;
      }
      const link = await admin.auth().generatePasswordResetLink(authUser.email);
      cuentas.push({ userName: data.userName, name: data.name, link });
    } catch (e) {
      console.error('Cuenta omitida:', doc.id, e.message);
    }
  }

  if (cuentas.length === 0) return;

  const bloques = cuentas
    .map(
      (c) => `<p>Usuario: <b>${esc(c.userName)}</b><br>
              <a href="${c.link}">Crear nueva contraseña</a></p>`
    )
    .join('');

  console.log('Enviando correo a', email);

  await transporter.sendMail({
    from: `"Punto de Venta" <${GMAIL_USER}>`,
    to: email,
    subject: 'Restablece tu contraseña',
    html: `<p>Hola ${esc(cuentas[0].name)},</p>
           <p>Recibimos una solicitud para restablecer tu contraseña.</p>
           ${bloques}
           <p>Si no fuiste tú, ignora este correo.</p>`,
  });

  console.log('Correo de recuperación enviado a', email);
}

const app = express();
app.use(cors());
app.use(express.json());

app.post('/recuperar', (req, res) => {
  const email = String(req.body?.email || '').trim().toLowerCase();

  // Responde de inmediato y siempre igual, exista o no el correo.
  res.json({ ok: true });

  if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email)) return;

  const ahora = Date.now();
  if (ahora - (ultimos.get(email) || 0) < 60000) {
    console.log('Solicitud ignorada (muy seguida):', email);
    return;
  }
  ultimos.set(email, ahora);

  console.log('Solicitud de recuperación para', email);

  // El trabajo pesado sigue en segundo plano.
  enviarRecuperacion(email).catch((e) => {
    console.error('Error en recuperación:', e.message);
  });
});

app.listen(PORT, '0.0.0.0', () => {
  console.log(`Recuperación activa en http://localhost:${PORT}`);
});