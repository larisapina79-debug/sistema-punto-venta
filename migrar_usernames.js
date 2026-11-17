const admin = require('firebase-admin');
admin.initializeApp({credential: admin.credential.applicationDefault()});
const db = admin.firestore();
const apply = process.argv.includes('--apply');
(async () => {
  const profiles = await db.collection('users').get();
  for (const doc of profiles.docs) {
    const d = doc.data();
    const username = String(d.userName || '').trim().toLowerCase();
    if (!username || !d.authUid) { console.log('OMITIR', doc.id); continue; }
    try {
      const auth = await admin.auth().getUser(d.authUid);
      if (!auth.email) { console.log('SIN EMAIL AUTH', username); continue; }
      const ref = db.collection('usernames').doc(username);
      const existing = await ref.get();
      if (existing.exists) {
        if (existing.data().authEmail !== auth.email.toLowerCase()) console.log('CONFLICTO', username);
        continue;
      }
      console.log(apply ? 'CREAR' : 'PREVISUALIZAR', username, auth.email);
      if (apply) await ref.create({authEmail: auth.email.toLowerCase(), userDocId: doc.id});
    } catch (e) { console.error('ERROR', username, e.message); }
  }
})().catch(console.error);
