const preview = document.querySelector('#screen');
const choices = document.querySelectorAll('[data-shot]');
const descriptions = {
  analytics: 'Usage Analytics with a daily budget, token chart and activity by hour.',
  settings: 'Appearance in dark mode, with the menu bar preview and four icon choices.',
  warnings: 'Notification settings including warning levels, cooldown and quiet hours.'
};
for (const choice of choices) {
  choice.addEventListener('click', event => {
    if (event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) return;
    event.preventDefault();
    for (const other of choices) other.removeAttribute('aria-current');
    choice.setAttribute('aria-current', 'true');
    const img = preview.querySelector('img');
    img.src = preview.href = choice.href;
    img.alt = descriptions[choice.dataset.shot];
    preview.setAttribute('aria-label', 'Open full-size ' + choice.querySelector('strong').textContent + ' screenshot');
  });
}
