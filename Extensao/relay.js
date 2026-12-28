// Liga a página à extensão.
document.addEventListener("dedilha-track", (event) => {
  // Falha se a extensão foi atualizada com a página aberta.
  try { chrome.runtime.sendMessage(JSON.parse(event.detail)).catch(() => {}); } catch {}
});
chrome.runtime.onMessage.addListener((command) => { document.dispatchEvent(new CustomEvent("dedilha-command", { detail: command })); });
addEventListener("pagehide", () => { try { chrome.runtime.sendMessage(null).catch(() => {}); } catch {} });
