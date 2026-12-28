(() => {
    const resName = typeof GetParentResourceName === 'function' ? GetParentResourceName() : 'ez_auth';

    const app = document.getElementById('app');
    const card = document.getElementById('card-wrapper');
    const glare = document.getElementById('card-glare');
    const alertBox = document.getElementById('alert-box');
    const serverNameEl = document.getElementById('server-name');
    const serverSubEl = document.getElementById('server-subtitle');

    const pillDiscord = document.getElementById('pill-discord');
    const pillCfx = document.getElementById('pill-cfx');
    const pillBypass = document.getElementById('pill-bypass');

    const views = {
        register: document.getElementById('view-register'),
        verify: document.getElementById('view-verify'),
        login: document.getElementById('view-login'),
        forgot: document.getElementById('view-forgot'),
    };

    let resendTimer = null;
    let resetStep = 1;

    // ========================
    // NUI Helper
    // ========================
    async function post(endpoint, body = {}) {
        try {
            const res = await fetch(`https://${resName}/${endpoint}`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(body),
            });
            return await res.json();
        } catch (err) {
            return { ok: false, err: 'Could not reach server. Please try again.' };
        }
    }

    function showAlert(msg, type = 'error') {
        alertBox.textContent = msg;
        alertBox.className = `alert depth-30 ${type}`;
        if (type === 'error') {
            card.classList.remove('shake');
            void card.offsetWidth;
            card.classList.add('shake');
        }
    }

    function clearAlert() {
        alertBox.classList.add('hidden');
    }

    function setLoading(btn, loading) {
        if (!btn) return;
        btn.disabled = loading;
        const spinner = btn.querySelector('.spinner');
        if (spinner) spinner.classList.toggle('hidden', !loading);
    }

    function switchView(name) {
        clearAlert();
        Object.keys(views).forEach((k) => {
            views[k].classList.toggle('hidden', k !== name);
        });
        if (name === 'verify') {
            const first = document.querySelector('.otp-box');
            if (first) setTimeout(() => first.focus(), 120);
        }
    }

    function updateBadges(state) {
        const dDot = pillDiscord.querySelector('.dot');
        const cDot = pillCfx.querySelector('.dot');
        dDot.className = `dot ${state.discordLinked ? 'ok' : ''}`;
        cDot.className = `dot ${state.cfxLinked ? 'ok' : ''}`;
        pillBypass.classList.toggle('hidden', !state.isBypassed);
    }

    function startResendCooldown(seconds) {
        const btn = document.getElementById('btn-resend');
        if (resendTimer) clearInterval(resendTimer);
        let left = Math.max(1, Number(seconds) || 60);
        btn.disabled = true;
        btn.textContent = `Resend (${left}s)`;
        resendTimer = setInterval(() => {
            left -= 1;
            if (left <= 0) {
                clearInterval(resendTimer);
                btn.disabled = false;
                btn.textContent = 'Resend Code';
            } else {
                btn.textContent = `Resend (${left}s)`;
            }
        }, 1000);
    }

    // ========================
    // 3D Tilt & Specular Glare
    // ========================
    let targetRx = 0, targetRy = 0, curRx = 0, curRy = 0;
    let mouseNx = 0, mouseNy = 0;

    document.addEventListener('mousemove', (e) => {
        const w = window.innerWidth;
        const h = window.innerHeight;
        mouseNx = (e.clientX / w - 0.5) * 2;
        mouseNy = (e.clientY / h - 0.5) * 2;

        targetRy = mouseNx * 10;
        targetRx = -mouseNy * 8;

        const gx = (e.clientX / w) * 100;
        const gy = (e.clientY / h) * 100;
        glare.style.background = `radial-gradient(circle at ${gx}% ${gy}%, rgba(255,255,255,0.14), transparent 52%)`;
    });

    function animateTilt() {
        curRx += (targetRx - curRx) * 0.08;
        curRy += (targetRy - curRy) * 0.08;
        card.style.transform = `rotateX(${curRx.toFixed(2)}deg) rotateY(${curRy.toFixed(2)}deg)`;
        requestAnimationFrame(animateTilt);
    }
    animateTilt();

    // ========================
    // 3D Ambient Particle Canvas
    // ========================
    const canvas = document.getElementById('bg-canvas');
    const ctx = canvas.getContext('2d');
    let cw = 0, ch = 0;
    const particles = [];

    function resizeCanvas() {
        cw = canvas.width = window.innerWidth;
        ch = canvas.height = window.innerHeight;
    }
    resizeCanvas();
    window.addEventListener('resize', resizeCanvas);

    for (let i = 0; i < 65; i++) {
        particles.push({
            x: (Math.random() - 0.5) * 1600,
            y: (Math.random() - 0.5) * 900,
            z: Math.random() * 900 + 100,
            s: Math.random() * 2 + 0.8,
            c: i % 3 === 0 ? '99,102,241' : '56,189,248',
        });
    }

    function renderParticles() {
        ctx.clearRect(0, 0, cw, ch);
        const cx = cw / 2 + mouseNx * -28;
        const cy = ch / 2 + mouseNy * -20;

        for (let i = 0; i < particles.length; i++) {
            const p = particles[i];
            p.z -= 1.2;
            if (p.z <= 20) {
                p.z = 1000;
                p.x = (Math.random() - 0.5) * 1600;
                p.y = (Math.random() - 0.5) * 900;
            }
            const scale = 320 / p.z;
            const sx = cx + p.x * scale;
            const sy = cy + p.y * scale;
            const alpha = Math.min(0.85, (1 - p.z / 1000) * 0.9);

            ctx.beginPath();
            ctx.arc(sx, sy, p.s * scale, 0, Math.PI * 2);
            ctx.fillStyle = `rgba(${p.c}, ${alpha.toFixed(2)})`;
            ctx.fill();
        }
        requestAnimationFrame(renderParticles);
    }
    renderParticles();

    // ========================
    // OTP 6-Digit Cubes UX
    // ========================
    const otpBoxes = Array.from(document.querySelectorAll('.otp-box'));
    otpBoxes.forEach((box, idx) => {
        box.addEventListener('focus', () => {
            box.select();
        });
        box.addEventListener('input', () => {
            box.value = box.value.replace(/\D/g, '').slice(0, 1);
            if (box.value && idx < otpBoxes.length - 1) {
                otpBoxes[idx + 1].focus();
            }
        });
        box.addEventListener('keydown', (e) => {
            if (e.key === 'Backspace' && !box.value && idx > 0) {
                otpBoxes[idx - 1].value = '';
                otpBoxes[idx - 1].focus();
            } else if (e.key === 'ArrowLeft' && idx > 0) {
                otpBoxes[idx - 1].focus();
            } else if (e.key === 'ArrowRight' && idx < otpBoxes.length - 1) {
                otpBoxes[idx + 1].focus();
            }
        });
        box.addEventListener('paste', (e) => {
            e.preventDefault();
            const pasted = (e.clipboardData.getData('text') || '').replace(/\D/g, '').slice(0, 6);
            pasted.split('').forEach((ch, i) => {
                if (otpBoxes[i]) otpBoxes[i].value = ch;
            });
            const focusIdx = Math.min(pasted.length, otpBoxes.length - 1);
            if (otpBoxes[focusIdx]) otpBoxes[focusIdx].focus();
        });
    });

    // Password eye toggle
    document.querySelectorAll('.toggle-pw').forEach((btn) => {
        btn.addEventListener('click', () => {
            const input = document.getElementById(btn.dataset.target);
            if (!input) return;
            input.type = input.type === 'password' ? 'text' : 'password';
        });
    });

    // Navigation buttons
    document.getElementById('to-login-from-reg').addEventListener('click', () => switchView('login'));
    document.getElementById('to-reg-from-login').addEventListener('click', () => switchView('register'));
    document.getElementById('to-forgot').addEventListener('click', () => {
        resetStep = 1;
        document.getElementById('reset-step-2').classList.add('hidden');
        document.getElementById('btn-reset-label').textContent = 'Send Reset Code';
        switchView('forgot');
    });
    document.getElementById('to-login-from-forgot').addEventListener('click', () => switchView('login'));
    document.getElementById('btn-toggle-change-email').addEventListener('click', () => {
        document.getElementById('change-email-box').classList.toggle('hidden');
    });

    // ========================
    // Form Handlers
    // ========================
    views.register.addEventListener('submit', async (e) => {
        e.preventDefault();
        clearAlert();

        const username = document.getElementById('reg-username').value.trim();
        const email = document.getElementById('reg-email').value.trim().toLowerCase();
        const password = document.getElementById('reg-password').value;
        const confirmPassword = document.getElementById('reg-confirm').value;

        if (!username) {
            showAlert('Please enter a username.');
            return;
        }
        if (!/^[^\s@]+@gmail\.com$/i.test(email)) {
            showAlert('Please enter a valid @gmail.com email address.');
            return;
        }
        if (password.length < 6) {
            showAlert('Password must be at least 6 characters.');
            return;
        }
        if (password !== confirmPassword) {
            showAlert('Passwords do not match.');
            return;
        }

        const btn = document.getElementById('btn-register');
        setLoading(btn, true);

        const res = await post('register', {
            username,
            email,
            password,
            confirmPassword,
        });

        setLoading(btn, false);
        if (!res.ok) {
            showAlert(res.err || 'Registration failed.');
            return;
        }

        document.getElementById('verify-email-mask').textContent = res.maskedEmail || '***@gmail.com';
        otpBoxes.forEach((b) => (b.value = ''));
        switchView('verify');
        if (res.mailSent) {
            showAlert(res.devFallback ? 'DEV MODE: Check server console for your 6-digit OTP code.' : 'Verification code sent to your Gmail!', 'success');
        } else {
            showAlert(res.mailWarning || 'Account created, but email failed to send. Contact an admin.', 'error');
        }
        startResendCooldown(res.resendCooldown || 60);
    });

    views.verify.addEventListener('submit', async (e) => {
        e.preventDefault();
        clearAlert();
        const code = otpBoxes.map((b) => b.value).join('');
        if (code.length !== 6) {
            showAlert('Please enter all 6 digits.');
            return;
        }

        const btn = document.getElementById('btn-verify');
        setLoading(btn, true);
        const res = await post('verify', { code });
        setLoading(btn, false);

        if (!res.ok) {
            showAlert(res.err || 'Verification failed.');
            return;
        }
        showAlert(`Gmail verified! Welcome, ${res.username}. Opening multicharacter...`, 'success');
    });

    document.getElementById('btn-resend').addEventListener('click', async () => {
        clearAlert();
        const res = await post('resendOtp');
        if (!res.ok) {
            showAlert(res.err || 'Could not resend code.');
            if (res.cooldown) startResendCooldown(res.cooldown);
            return;
        }
        showAlert(res.devFallback ? 'DEV MODE: New OTP printed to server console.' : 'A new 6-digit code has been sent to your Gmail.', 'success');
        startResendCooldown(res.resendCooldown || 60);
    });

    document.getElementById('btn-save-email').addEventListener('click', async () => {
        clearAlert();
        const newEmail = document.getElementById('new-email-input').value.trim().toLowerCase();
        if (!/^[^\s@]+@gmail\.com$/i.test(newEmail)) {
            showAlert('Please enter a valid @gmail.com email address.');
            return;
        }
        const res = await post('changeEmail', { email: newEmail });
        if (!res.ok) {
            showAlert(res.err || 'Could not update Gmail.');
            return;
        }
        document.getElementById('verify-email-mask').textContent = res.maskedEmail;
        document.getElementById('change-email-box').classList.add('hidden');
        showAlert('Gmail updated! A new verification code has been sent.', 'success');
        startResendCooldown(res.resendCooldown || 60);
    });

    views.login.addEventListener('submit', async (e) => {
        e.preventDefault();
        clearAlert();
        const btn = document.getElementById('btn-login');
        setLoading(btn, true);

        const res = await post('login', {
            username: document.getElementById('login-username').value.trim(),
            password: document.getElementById('login-password').value,
        });

        setLoading(btn, false);
        if (res.needsVerify) {
            document.getElementById('verify-email-mask').textContent = res.maskedEmail || '***@gmail.com';
            switchView('verify');
            showAlert(res.err || 'Please verify your Gmail first.', 'info');
            startResendCooldown(60);
            return;
        }
        if (!res.ok) {
            showAlert(res.err || 'Login failed.');
            return;
        }
        showAlert(`Welcome back, ${res.username}! Loading characters...`, 'success');
    });

    views.forgot.addEventListener('submit', async (e) => {
        e.preventDefault();
        clearAlert();
        const btn = document.getElementById('btn-reset');
        const email = document.getElementById('reset-email').value.trim().toLowerCase();
        if (resetStep === 1 && !/^[^\s@]+@gmail\.com$/i.test(email)) {
            showAlert('Please enter your registered @gmail.com address.');
            return;
        }
        setLoading(btn, true);

        if (resetStep === 1) {
            const res = await post('requestReset', { email });
            setLoading(btn, false);
            if (!res.ok) {
                showAlert(res.err || 'Could not send reset code.');
                return;
            }
            resetStep = 2;
            document.getElementById('reset-step-2').classList.remove('hidden');
            document.getElementById('btn-reset-label').textContent = 'Reset Password';
            showAlert(res.devFallback ? 'DEV MODE: Reset code printed in server console.' : 'If that Gmail exists, a reset code was sent.', 'success');
        } else {
            const res = await post('confirmReset', {
                email,
                code: document.getElementById('reset-code').value.trim(),
                newPassword: document.getElementById('reset-new-pw').value,
            });
            setLoading(btn, false);
            if (!res.ok) {
                showAlert(res.err || 'Password reset failed.');
                return;
            }
            switchView('login');
            showAlert('Password updated! You can now sign in.', 'success');
        }
    });

    // ========================
    // FiveM Message Listener
    // ========================
    window.addEventListener('message', (event) => {
        const data = event.data;
        if (!data) return;

        if (data.action === 'open') {
            const state = data.state || {};
            if (state.serverName) serverNameEl.textContent = state.serverName;
            if (state.serverSubtitle) serverSubEl.textContent = state.serverSubtitle;
            updateBadges(state);

            if (state.usernameHint) {
                document.getElementById('login-username').value = state.usernameHint;
            }
            if (state.maskedEmail) {
                document.getElementById('verify-email-mask').textContent = state.maskedEmail;
            }
            if (state.forgotEnabled === false) {
                document.getElementById('to-forgot').classList.add('hidden');
            }

            app.classList.remove('hidden');
            switchView(state.mode === 'login' ? 'login' : (state.mode === 'verify' ? 'verify' : 'register'));
        } else if (data.action === 'close') {
            app.classList.add('hidden');
            if (resendTimer) clearInterval(resendTimer);
        }
    });
})();
