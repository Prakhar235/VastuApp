// Firebase web config for the "Vastu Talks Admin" web app (public by design;
// access is controlled by firestore.rules, not by this key).
export const firebaseConfig = {
  apiKey: "AIzaSyAgDM1AiCx6YnYiSuANLog6eXObCBfalSM",
  authDomain: "vastu-app-1075f.firebaseapp.com",
  projectId: "vastu-app-1075f",
  storageBucket: "vastu-app-1075f.firebasestorage.app",
  messagingSenderId: "200990430264",
  appId: "1:200990430264:web:11b9a0e17e5869ebf582cd",
};

// Who may sign in. Keep in step with isAdmin() in firestore.rules, which is
// what actually protects the data; this list only gives a friendly message.
export const ADMIN_EMAILS = ["vastucompanyapp@gmail.com"];
