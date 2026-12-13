'use strict';

let installPrompt;
const isStandalone = window.matchMedia('(display-mode: standalone)').matches || navigator.standalone === true;

function setInstallAvailable() {
  const button = document.getElementById('installApp');
  if (button && !isStandalone) button.hidden = false;
}

window.addEventListener('beforeinstallprompt', event => {
  event.preventDefault();
  installPrompt = event;
  setInstallAvailable();
});

window.addEventListener('appinstalled', () => {
  const button = document.getElementById('installApp');
  if (button) button.hidden = true;
  installPrompt = undefined;
});

document.addEventListener('DOMContentLoaded', () => {
  const button = document.getElementById('installApp');
  if (!button) return;

  button.addEventListener('click', async () => {
    if (!installPrompt) {
      document.getElementById('installDialog')?.showModal();
      return;
    }

    const prompt = installPrompt;
    installPrompt = undefined;
    await prompt.prompt();
    await prompt.userChoice;
    button.hidden = true;
  });

  setInstallAvailable();
});

if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('/service-worker.js')
      .catch(error => console.error('Could not register the app service worker.', error));
  });
}
