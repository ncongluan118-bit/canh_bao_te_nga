/**
 * Cloud Functions — duong du phong cho thong bao day (FCM).
 *
 * Khi node gap Server, Server tu gui FCM va danh dau `notified: true`.
 * Khi node KHONG gap Server (ghi thang len Firebase qua Wi-Fi hoac 4G), cac ham duoi day gui thong bao
 * thay Server, de app van bao ngay ca khi dang chay nen.
 * Can goi Blaze (tra theo luong dung) de deploy: firebase deploy --only functions
 */
const { onValueCreated, onValueWritten } = require("firebase-functions/v2/database");
const { initializeApp } = require("firebase-admin/app");
const { getMessaging } = require("firebase-admin/messaging");

initializeApp();
const TOPIC = "fall_alerts";
const REGION = "asia-southeast1";

function send(title, body, data) {
  return getMessaging().send({
    topic: TOPIC,
    notification: { title, body },
    data,
    android: {
      priority: "high",
      ttl: 900 * 1000,
      notification: { channelId: "fall_alert", sound: "default", priority: "max", visibility: "public" },
    },
  });
}

// Canh bao te nga moi do node ghi truc tiep
exports.onFallAlert = onValueCreated({ ref: "/system/alerts/{alertId}", region: REGION }, async (event) => {
  const a = event.data.val() || {};
  if (a.notified) return; // Server da gui roi
  const kind = a.kind === "still" ? "bất động" : "còn cử động";
  const net = a.via === "4g" ? "4G" : "Wi-Fi";
  await send("⚠️ PHÁT HIỆN TÉ NGÃ", `Node báo qua ${net} (${kind}). Mở app để xem.`,
    { type: "fall", alertId: event.params.alertId });
  await event.data.ref.child("notified").set(true);
});

// Moc "bat dong 10 giay" do node ghi truc tiep
exports.onFallStill = onValueCreated({ ref: "/system/alerts/{alertId}/timeline/still", region: REGION }, async (event) => {
  const parent = (await event.data.ref.parent.parent.get()).val() || {};
  if (parent.via === "server" || parent.via === "test") return; // Server da gui
  await send("🚨 Người bệnh BẤT ĐỘNG sau té ngã", "Đã bất động hơn 10 giây. Kiểm tra ngay!",
    { type: "fall", alertId: event.params.alertId });
});

// Node chuyen sang gui truc tiep qua 4G -> bao nguoi than biet node dang mat Wi-Fi
exports.onNodeNetwork = onValueWritten({ ref: "/system/node/status/net", region: REGION }, async (event) => {
  const before = event.data.before.val();
  const after = event.data.after.val();
  if (before !== after && after === "4g") {
    await send("📶 Node đang dùng 4G", "Node mất Wi-Fi, đang gửi dữ liệu qua 4G.", { type: "node_net" });
  }
});
