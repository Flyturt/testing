// Only the embedded first-party preview is served in this isolated session.
// An acknowledged frame gets one input response. No free-running render loop.
async function sendPhoneFrames() {
  const width = 512, height = 1024;
  const canvas = document.createElement('canvas');
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext('2d', {alpha:false, willReadFrequently:true});
  const xml = new XMLSerializer();
  const style = document.createElement('style');
  style.textContent = document.querySelector('style').textContent.replaceAll('svg{', '#phone svg{');
  const css = xml.serializeToString(style);
  const buffer = new Uint8Array(64+width*height*4);
  const header = new DataView(buffer.buffer);
  header.setUint32(0, 0x56504846, true);
  header.setUint32(4, width, true);
  header.setUint32(8, height, true);
  let sequence = 0;
  while (phone.owner === 'Neon') {
    // Headless Chromium can move activeElement without dispatching focusin.
    for (const control of controls()) {
      control.classList.toggle('focused', control === document.activeElement);
    }
    const clone = $('phone').cloneNode(true);
    clone.style.cssText = document.documentElement.style.cssText;
    const field = clone.querySelector('input');
    if (field) field.setAttribute('value', $('query').value);
    const markup = '<svg xmlns="http://www.w3.org/2000/svg" width="512" height="1024">' +
      '<foreignObject width="512" height="1024">' + css + xml.serializeToString(clone) +
      '</foreignObject></svg>';
    const img = new Image();
    img.src='data:image/svg+xml;charset=utf-8,'+encodeURIComponent(markup);
    await img.decode();
    ctx.drawImage(img, 0, 0);
    const rgba = ctx.getImageData(0, 0, width, height).data;
    header.setUint32(12, ++sequence, true);
    for(let i=0; i<rgba.length; i+=4) {
      buffer[64+i] = rgba[i+2];
      buffer[65+i] = rgba[i+1];
      buffer[66+i] = rgba[i];
      buffer[67+i] = 255;
    }
    const response = await fetch('frame', {method:'POST', body:buffer, cache:'no-store'});
    if (!response.ok) return;
    const input = await response.text();
    if (input === 'stop') return;
    if (input !== 'refresh') command(input);
  }
  const destination = builtins.indexOf(phone.owner);
  await fetch('handoff', {method:'POST', body:new Uint8Array([destination+1])});
}
sendPhoneFrames().catch(error => fetch('error', {method:'POST',body:error.name}));
