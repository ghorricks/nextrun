// Next-Run update worker (Cloudflare Workers).
//
// The Next's ".http" dot command has no HTTPS, so this worker answers plain HTTP and
// fetches from GitHub over HTTPS on the Next's behalf. Same scheme as 3DSC3:
//
//   GET /?version                      -> version.txt: "build,path,size,crc32"
//   GET /?download=<path>&part=<n>     -> bytes n*60928 .. (n+1)*60928-1 of <path>
//
// Only engine builds (releases/NextRun_yymmdd.xx.nex) can be downloaded. They contain
// no ROM data: each player makes NEXTRUN.DAT from their own OutRun ROMs.

const REPO = "https://raw.githubusercontent.com/ghorricks/nextrun/main/";
const PART = 60928;
const RELEASE = /^releases\/NextRun_\d{6}\.\d{2}\.nex$/;

function text(body, status = 200) {
  return new Response(body, {
    status,
    headers: { "content-type": "text/plain; charset=us-ascii", "cache-control": "no-store" },
  });
}

async function fromGitHub(path) {
  // short edge cache so a push shows up within a minute
  const r = await fetch(REPO + path, { cf: { cacheTtl: 60, cacheEverything: true } });
  return r.ok ? r : null;
}

export default {
  async fetch(request) {
    const url = new URL(request.url);
    const q = url.searchParams;

    if (q.has("version")) {
      const r = await fromGitHub("version.txt");
      if (!r) return text("ERROR no version\n", 502);
      const line = (await r.text()).split(/\r?\n/)[0].trim();
      return text(line + "\n");
    }

    if (q.has("download")) {
      const path = q.get("download");
      const part = parseInt(q.get("part") || "0", 10);
      if (!RELEASE.test(path) || !(part >= 0 && part < 24)) return text("ERROR bad request\n", 400);
      const r = await fromGitHub(path);
      if (!r) return text("ERROR not found\n", 404);
      const all = new Uint8Array(await r.arrayBuffer());
      const slice = all.subarray(part * PART, Math.min(all.length, (part + 1) * PART));
      if (slice.length === 0) return text("ERROR no such part\n", 404);
      return new Response(slice, {
        headers: { "content-type": "application/octet-stream", "cache-control": "no-store" },
      });
    }

    return text("Next-Run update server: /?version or /?download=<path>&part=<n>\n");
  },
};
