const input = document.querySelector('#dmg');
const result = document.querySelector('output');
const expected = document.querySelector('#digest').textContent.trim();
let selection = 0;
if (window.crypto?.subtle && window.File?.prototype.arrayBuffer) {
  document.querySelector('#checker').hidden = false;
  input.addEventListener('change', async () => {
    const current = ++selection;
    const file = input.files[0];
    result.textContent = '';
    result.removeAttribute('class');
    if (!file) return;
    if (file.size !== 4121600) {
      result.className = 'error';
      result.textContent = 'File size mismatch. Do not install. Choose the original TokenBar 1.5 disk image.';
      return;
    }
    result.textContent = 'Checking the file on this device…';
    try {
      const digest = await crypto.subtle.digest('SHA-256', await file.arrayBuffer());
      if (current !== selection) return;
      const actual = Array.from(new Uint8Array(digest), b => b.toString(16).padStart(2, '0')).join('');
      const ok = actual === expected;
      result.className = ok ? 'match' : 'error';
      result.textContent = ok
        ? 'Checksum matches the TokenBar 1.5 release.'
        : 'Checksum mismatch. Do not install this file.';
    } catch {
      if (current === selection) result.textContent = 'Unable to read the file. Use the Terminal instructions below.';
    }
  });
}
