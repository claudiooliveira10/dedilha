// Corre na própria página: só daqui se vê a faixa que o site anuncia e se podem usar os botões dele.
(() => {
  // Uma atualização da extensão volta a entrar nas páginas abertas.
  const mark = Symbol.for("dedilha");
  if (window[mark]) return;
  window[mark] = true;

  const handlers = {};
  let current = null, timer = null;

  const setHandler = MediaSession.prototype.setActionHandler;
  MediaSession.prototype.setActionHandler = function (action, handler) {
    setHandler.call(this, action, handler);
    handlers[action] = handler;
  };

  // Um leitor pode nunca entrar na página (new Audio()), por isso não basta ouvir os eventos do documento.
  const play = HTMLMediaElement.prototype.play;
  HTMLMediaElement.prototype.play = function () { watch(this); return play.call(this); };
  document.addEventListener("play", (event) => watch(event.target), true);

  const watched = new WeakSet();
  function watch(media) {
    if (!(media instanceof HTMLMediaElement) || watched.has(media)) return;
    watched.add(media);
    for (const name of ["playing", "pause", "ended", "seeked", "loadedmetadata", "volumechange", "emptied"]) media.addEventListener(name, () => changed(media));
  }

  // Ficam de fora anúncios mudos e sons curtos de interface.
  const counts = (media) => !media.muted && media.volume > 0 && media.duration >= 15;

  function changed(media) {
    if (!media.paused && counts(media)) current = media;
    if (media === current) report();
  }

  function report() {
    clearTimeout(timer);
    const info = navigator.mediaSession.metadata, isOver = !current || !current.src && !current.currentSrc && !current.srcObject;
    const track = isOver ? null : {
      title: info?.title || document.title, artist: info?.artist || "", isPlaying: !current.paused && !current.ended,
      duration: Number.isFinite(current.duration) ? current.duration : null, position: current.currentTime,
    };
    document.dispatchEvent(new CustomEvent("dedilha-track", { detail: JSON.stringify(track) }));
    // O título pode chegar depois do som, e a posição acerta-se.
    if (track?.isPlaying) timer = setTimeout(report, 5000);
  }

  document.addEventListener("dedilha-command", (event) => {
    if (!current) return;
    switch (event.detail) {
      case "playPause": {
        const handler = handlers[current.paused ? "play" : "pause"];
        if (handler) handler({ action: current.paused ? "play" : "pause" }); else if (current.paused) current.play(); else current.pause();
        break;
      }
      case "next": handlers.nexttrack?.({ action: "nexttrack" }); break;
      case "previous": handlers.previoustrack?.({ action: "previoustrack" }); break;
    }
    setTimeout(report, 300);
  });

  // Se a página já estava aberta, o que toca começou antes.
  for (const media of document.querySelectorAll("audio, video")) { watch(media); changed(media); }
})();
