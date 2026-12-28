// Escolhe o separador que está a tocar e fala com a app Dedilha neste Mac, e só com ela.
const address = "ws://127.0.0.1:47615";
const tracks = new Map();
let socket = null, keepAlive = null;

const brands = navigator.userAgentData?.brands.map((item) => item.brand) ?? [];
const browser = ["Microsoft Edge", "Brave", "Google Chrome"].find((name) => brands.includes(name)) ?? "Chromium";

chrome.runtime.onMessage.addListener((track, sender) => {
  if (!sender.tab) return;
  const key = `${sender.tab.id}:${sender.frameId}`;
  if (track) tracks.set(key, { track, tab: sender.tab.id, frame: sender.frameId, at: track.isPlaying ? Date.now() : (tracks.get(key)?.at ?? 0) });
  else if (!tracks.delete(key)) return;
  update();
});
chrome.tabs.onRemoved.addListener((tab) => {
  for (const [key, item] of tracks) if (item.tab === tab) tracks.delete(key);
  update();
});

function best() {
  return [...tracks.values()].sort((a, b) => b.track.isPlaying - a.track.isPlaying || b.at - a.at)[0];
}

function update() {
  if (socket?.readyState === WebSocket.OPEN) return send();
  if (socket || !tracks.size) return;
  socket = new WebSocket(address);
  socket.onopen = () => {
    send();
    // Sem mensagens, o Chrome adormece a extensão e a ligação cai.
    keepAlive = setInterval(send, 20000);
  };
  socket.onmessage = ({ data }) => {
    const item = best();
    if (item) chrome.tabs.sendMessage(item.tab, data, { frameId: item.frame }).catch(() => {});
  };
  // Volta a tentar no aviso seguinte da página que está a tocar.
  socket.onclose = () => { clearInterval(keepAlive); socket = null; };
}

function send() {
  socket.send(JSON.stringify({ browser, track: best()?.track ?? null }));
  if (!tracks.size) socket.close();
}

// Entra também nos separadores que já estavam abertos, para não ser preciso recarregá-los.
chrome.runtime.onInstalled.addListener(async () => {
  for (const { id } of await chrome.tabs.query({ url: ["http://*/*", "https://*/*"] })) {
    const target = { tabId: id, allFrames: true };
    // Há páginas onde o Chrome não deixa entrar.
    chrome.scripting.executeScript({ target, files: ["relay.js"] })
      .then(() => chrome.scripting.executeScript({ target, files: ["page.js"], world: "MAIN" })).catch(() => {});
  }
});
