const form = document.getElementById('reset-form');
const password = document.getElementById('new-password');
const status = document.getElementById('reset-status');
const submit = form.querySelector('button');
const token = new URLSearchParams(window.location.search).get('token');

if (/^[a-f0-9]{64}$/i.test(token ?? '')) {
  form.hidden = false;
  form.addEventListener('submit', async (event) => {
    event.preventDefault();
    submit.disabled = true;
    status.textContent = 'Resetting password…';
    try {
      const response = await fetch('/api/auth/reset-password', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ token, newPassword: password.value }),
      });
      const result = await response.json();
      status.textContent = result.message;
      if (response.ok && result.success) {
        form.reset();
        form.hidden = true;
        window.history.replaceState(null, '', window.location.pathname);
      }
    } catch {
      status.textContent = 'Unable to reset your password. Try again.';
    } finally {
      submit.disabled = false;
    }
  });
} else {
  status.textContent = 'This reset link is invalid. Request a new link.';
}
