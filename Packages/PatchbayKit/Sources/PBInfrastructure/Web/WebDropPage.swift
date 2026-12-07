import Foundation

/// The one page the browser drop serves: drop or pick files to send them
/// to this device, and download what it has received.
enum WebDropPage {
    static func html(deviceName: String, base: String) -> String {
        template
            .replacingOccurrences(of: "__NAME__", with: escape(deviceName))
            .replacingOccurrences(of: "__BASE__", with: base)
    }

    private static func escape(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    private static let template = #"""
    <!doctype html>
    <html lang="en">
    <head>
    <meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>PATCHBAY · __NAME__</title>
    <style>
    :root{--bg:#0b0b0d;--card:#17171b;--line:#26262c;--text:#f2f2f5;--dim:#8d8d97;--accent:#a78bfa;--ok:#64d6a0;--err:#ff7885}
    @media (prefers-color-scheme: light){:root{--bg:#f4f4f6;--card:#fff;--line:#e4e4ea;--text:#151518;--dim:#6c6c76;--accent:#795dde;--ok:#27865c;--err:#c54e58}}
    *{box-sizing:border-box}
    body{margin:0;background:var(--bg);color:var(--text);font:15px/1.45 -apple-system,BlinkMacSystemFont,"Segoe UI",Inter,sans-serif}
    main{max-width:720px;margin:0 auto;padding:40px 20px 80px}
    .brand{font:600 13px ui-monospace,SFMono-Regular,Consolas,monospace;letter-spacing:.14em;color:var(--dim)}
    h1{font-size:30px;margin:6px 0 28px;letter-spacing:-.01em}
    h1 span{color:var(--accent)}
    #drop{position:relative;border-radius:24px;background:var(--card);padding:46px 24px;text-align:center;cursor:pointer;overflow:hidden;
      background-image:radial-gradient(circle,var(--line) 1.2px,transparent 1.3px);background-size:9px 9px;transition:transform .35s cubic-bezier(.2,.9,.3,1.2)}
    #drop::after{content:"";position:absolute;inset:0;border-radius:24px;border:1.5px dashed var(--line);pointer-events:none;transition:border-color .2s}
    #drop.over{transform:scale(1.015)}
    #drop.over::after{border-color:var(--accent)}
    #drop b{display:block;font-size:19px;margin-bottom:4px}
    #drop small{color:var(--dim)}
    input{display:none}
    h2{font-size:13px;font-weight:600;letter-spacing:.1em;text-transform:uppercase;color:var(--dim);margin:36px 0 10px}
    .row{background:var(--card);border-radius:16px;padding:14px 16px;margin:8px 0;animation:in .45s cubic-bezier(.2,.9,.3,1.1)}
    @keyframes in{from{opacity:0;transform:translateY(8px) scale(.98);filter:blur(6px)}}
    .top{display:flex;gap:12px;align-items:baseline}
    .name{flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-weight:600}
    .meta{font:12px ui-monospace,SFMono-Regular,Consolas,monospace;color:var(--dim);white-space:nowrap}
    .bar{height:10px;margin-top:10px;border-radius:5px;background:var(--line);overflow:hidden}
    .bar i{display:block;height:100%;width:0;border-radius:5px;transition:width .15s linear;
      background:radial-gradient(circle,var(--accent) 1.6px,transparent 1.8px) 0 0/6px 6px,color-mix(in srgb,var(--accent) 22%,transparent)}
    .ok .bar i{background:var(--ok)} .err .bar i{background:var(--err)}
    .ok .meta.state{color:var(--ok)} .err .meta.state{color:var(--err)}
    a.file{display:flex;gap:12px;align-items:baseline;color:inherit;text-decoration:none}
    a.file:hover .name{color:var(--accent)}
    .empty{color:var(--dim);padding:6px 2px}
    footer{margin-top:40px;color:var(--dim);font-size:12px}
    </style>
    </head>
    <body>
    <main>
      <div class="brand">PATCHBAY</div>
      <h1>Send to <span>__NAME__</span></h1>
      <label id="drop">
        <b>Drop files here</b>
        <small>or click to choose · any size · checked with SHA-256</small>
        <input id="pick" type="file" multiple>
      </label>
      <div id="queue"></div>
      <h2>On the iPhone</h2>
      <div id="files"><div class="empty">Loading…</div></div>
      <footer>Keep PATCHBAY open on the iPhone while files move. Local Wi-Fi only.</footer>
    </main>
    <script>
    const BASE = "__BASE__";
    const $ = s => document.querySelector(s);
    const size = n => n < 1e3 ? n + " B" : n < 1e6 ? (n/1e3).toFixed(0) + " KB" : n < 1e9 ? (n/1e6).toFixed(1) + " MB" : (n/1e9).toFixed(2) + " GB";
    const esc = s => s.replace(/[&<>"]/g, c => ({"&":"&amp;","<":"&lt;",">":"&gt;",'"':"&quot;"}[c]));
    let chain = Promise.resolve();

    function enqueue(list) { for (const f of list) chain = chain.then(() => upload(f)); chain.then(loadFiles); }

    function upload(file) {
      const row = document.createElement("div");
      row.className = "row";
      row.innerHTML = `<div class="top"><span class="name">${esc(file.name)}</span><span class="meta state">waiting</span><span class="meta">${size(file.size)}</span></div><div class="bar"><i></i></div>`;
      $("#queue").prepend(row);
      const bar = row.querySelector("i"), state = row.querySelector(".state");
      return new Promise(done => {
        const xhr = new XMLHttpRequest(), start = performance.now();
        xhr.open("POST", BASE + "/upload");
        xhr.setRequestHeader("X-File-Name", encodeURIComponent(file.name));
        xhr.upload.onprogress = e => {
          if (!e.lengthComputable) return;
          const secs = (performance.now() - start) / 1000;
          bar.style.width = (e.loaded / e.total * 100) + "%";
          state.textContent = Math.floor(e.loaded / e.total * 100) + "% · " + (secs > 0 ? (e.loaded / secs / 1e6).toFixed(1) : "0") + " MB/s";
        };
        xhr.onload = () => {
          let reply = {};
          try { reply = JSON.parse(xhr.responseText); } catch (_) {}
          if (xhr.status === 200 && reply.ok) {
            row.classList.add("ok"); bar.style.width = "100%";
            state.textContent = "✓ verified " + reply.sha256.slice(0, 8);
          } else {
            row.classList.add("err"); state.textContent = "failed: " + (xhr.responseText || xhr.status);
          }
          done();
        };
        xhr.onerror = () => { row.classList.add("err"); state.textContent = "connection lost — is PATCHBAY open?"; done(); };
        state.textContent = "0%";
        xhr.send(file);
      });
    }

    async function loadFiles() {
      try {
        const files = await (await fetch(BASE + "/files", {cache: "no-store"})).json();
        $("#files").innerHTML = files.length ? files.map(f =>
          `<div class="row"><a class="file" href="${BASE}/files/${encodeURIComponent(f.name)}" download="${esc(f.name)}"><span class="name">${esc(f.name)}</span><span class="meta">${size(f.size)}</span><span class="meta">↓</span></a></div>`
        ).join("") : `<div class="empty">Nothing received yet.</div>`;
      } catch (_) {
        $("#files").innerHTML = `<div class="empty">Can't reach the iPhone. Is PATCHBAY open?</div>`;
      }
    }

    const drop = $("#drop");
    $("#pick").onchange = e => { enqueue(e.target.files); e.target.value = ""; };
    ["dragenter", "dragover"].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.add("over"); }));
    ["dragleave", "drop"].forEach(t => drop.addEventListener(t, e => { e.preventDefault(); drop.classList.remove("over"); }));
    drop.addEventListener("drop", e => enqueue(e.dataTransfer.files));
    loadFiles();
    </script>
    </body>
    </html>
    """#
}
