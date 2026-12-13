// Shared theme toggle, code tabs, installer switcher, and clipboard helpers
(function () {
  const saved = localStorage.getItem('asmvel-theme');
  if (saved) document.documentElement.setAttribute('data-theme', saved);

  document.addEventListener('DOMContentLoaded', () => {
    const tbtn = document.getElementById('themeBtn');
    if (tbtn) {
      const syncLabel = () => {
        const dark = document.documentElement.getAttribute('data-theme') === 'dark';
        tbtn.textContent = dark ? 'Light' : 'Dark';
      };
      syncLabel();
      tbtn.onclick = () => {
        const next = document.documentElement.getAttribute('data-theme') === 'dark' ? 'light' : 'dark';
        document.documentElement.setAttribute('data-theme', next);
        localStorage.setItem('asmvel-theme', next);
        syncLabel();
      };
    }

    // Installer tabs
    const installCmds = {
      unix: 'curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh',
      win:  'irm https://jordan-hall.github.io/asmvel/install.ps1 | iex',
      emb:  'curl -fsSL https://jordan-hall.github.io/asmvel/install.sh | sh -s -- --target=embedded'
    };
    const cmdEl = document.getElementById('installCmd');
    if (cmdEl) {
      document.querySelectorAll('.install-tab').forEach(btn => {
        btn.onclick = () => {
          document.querySelectorAll('.install-tab').forEach(b => b.classList.remove('active'));
          btn.classList.add('active');
          cmdEl.textContent = installCmds[btn.dataset.os];
        };
      });
      const copyBtn = document.getElementById('copyInstall');
      if (copyBtn) {
        copyBtn.onclick = () => {
          navigator.clipboard?.writeText(cmdEl.textContent);
          copyBtn.textContent = 'Copied';
          copyBtn.classList.add('copied');
          setTimeout(() => { copyBtn.textContent = 'Copy'; copyBtn.classList.remove('copied'); }, 1400);
        };
      }
    }

    // Code window tabs
    document.querySelectorAll('.code-tab[data-group]').forEach(btn => {
      btn.onclick = () => {
        const g = btn.dataset.group, t = btn.dataset.tab;
        document.querySelectorAll(`.code-tab[data-group="${g}"]`).forEach(b => b.classList.toggle('active', b === btn));
        document.querySelectorAll(`.code-pane[data-group="${g}"]`).forEach(p => p.classList.toggle('active', p.dataset.pane === t));
      };
    });
  });

  window.copyText = function (el, txt) {
    navigator.clipboard?.writeText(txt);
    const orig = el.textContent;
    el.textContent = 'Copied!';
    setTimeout(() => { el.textContent = orig; }, 1100);
  };
})();
