// Decode a PNG to raw RGBA in the browser without colour management or alpha premultiplication,
// so Terrarium elevation tiles keep their exact encoded values.
export async function decodePng(bytes) {
  const bmp = await createImageBitmap(new Blob([bytes], { type: 'image/png' }), { colorSpaceConversion: 'none', premultiplyAlpha: 'none' });
  const canvas = typeof OffscreenCanvas !== 'undefined' ? new OffscreenCanvas(bmp.width, bmp.height) : Object.assign(document.createElement('canvas'), { width: bmp.width, height: bmp.height });
  const ctx = canvas.getContext('2d', { willReadFrequently: true });
  ctx.drawImage(bmp, 0, 0);
  const img = ctx.getImageData(0, 0, bmp.width, bmp.height);
  bmp.close?.();
  return { width: img.width, height: img.height, data: img.data };
}

/** Build importer deps that fetch through a same-origin allow-listed proxy (/proxy?url=…). */
export function proxyImporterDeps(log) {
  const viaProxy = (url) => `/proxy?url=${encodeURIComponent(url)}`;
  const check = async (res, url) => {
    if (!res.ok) { const e = new Error(`HTTP ${res.status} for ${new URL(url).hostname}`); e.status = res.status; throw e; }
    return res;
  };
  return {
    log,
    async fetchText(url) { return (await check(await fetch(viaProxy(url)), url)).text(); },
    async fetchBytes(url) { return new Uint8Array(await (await check(await fetch(viaProxy(url)), url)).arrayBuffer()); },
    decodePng,
    yield: () => new Promise((r) => setTimeout(r, 0)),
  };
}
