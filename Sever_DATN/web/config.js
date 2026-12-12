// Cau hinh giao dien web giam sat.
// API_BASE: de trong ("") khi mo ngay tren server (http://localhost:5000);
//           khi host tren Vercel thi dat URL Cloudflare Tunnel, KHONG co dau "/" o cuoi.
//           Co the ghi de tam thoi: ?api_base=https://...
// FIREBASE_CONFIG: lay tu Firebase Console -> Project settings -> Your apps -> Web app (thong tin cong khai).
//           De null thi web tu hoi Server moi 3 giay thay vi nhan thoi gian thuc tu Firebase.
window.API_BASE = "";
window.FIREBASE_CONFIG = null;
/* vi du:
window.FIREBASE_CONFIG = {
  apiKey: "AIza...",
  authDomain: "<project>.firebaseapp.com",
  databaseURL: "https://<project>-default-rtdb.asia-southeast1.firebasedatabase.app",
  projectId: "<project>",
  appId: "1:...:web:..."
};
*/
(function () {
  try {
    const p = new URLSearchParams(window.location.search).get("api_base");
    if (p) window.API_BASE = p.replace(/\/$/, "");
  } catch (e) { /* bo qua */ }
})();
