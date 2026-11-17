
const admin = require('firebase-admin');

const serviceAccount = require('./serviceAccountKey.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
});

const db = admin.firestore();

async function main() {
  const snapshot = await db.collection('users').get();

  let actualizados = 0;

  for (const doc of snapshot.docs) {
    const data = doc.data();
    const uid = data.authUid;

    if (!uid || typeof uid !== 'string') {
      console.log(`OMITIDO ${doc.id}: sin authUid`);
      continue;
    }

    try {
      const authUser = await admin.auth().getUser(uid);
      const claims = authUser.customClaims || {};

      await admin.auth().setCustomUserClaims(uid, {
        ...claims,
        userDocId: doc.id,
      });

      console.log(
        `CORRECTO: ${data.userName || doc.id} -> ${doc.id}`
      );

      actualizados++;
    } catch (error) {
      console.error(
        `ERROR ${data.userName || doc.id}: ${error.message}`
      );
    }
  }

  console.log(`Usuarios actualizados: ${actualizados}`);
}

main()
  .then(() => process.exit(0))
  .catch((error) => {
    console.error(error);
    process.exit(1);
  });
