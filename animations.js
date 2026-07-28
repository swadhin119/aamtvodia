/* ======================================================
   AAMTV ODIA MEDIA NETWORK — animations.js
   GSAP scroll-triggered motion + hero particle system
   ====================================================== */

/* ---------- HERO PARTICLE / NEWS-NETWORK CANVAS ---------- */
(function initParticles() {
  const canvas = document.getElementById('particleCanvas');
  if (!canvas) return;
  const ctx = canvas.getContext('2d');
  let w, h, particles;

  const colors = ['#1E5AA8', '#5CCB29', '#E30613'];

  function resize() {
    w = canvas.width = canvas.offsetWidth;
    h = canvas.height = canvas.offsetHeight;
  }

  function createParticles() {
    const count = window.innerWidth < 768 ? 40 : 80;
    particles = Array.from({ length: count }, () => ({
      x: Math.random() * w,
      y: Math.random() * h,
      r: Math.random() * 2 + 0.6,
      vx: (Math.random() - 0.5) * 0.3,
      vy: (Math.random() - 0.5) * 0.3,
      color: colors[Math.floor(Math.random() * colors.length)]
    }));
  }

  function connectLines() {
    for (let i = 0; i < particles.length; i++) {
      for (let j = i + 1; j < particles.length; j++) {
        const p1 = particles[i], p2 = particles[j];
        const dist = Math.hypot(p1.x - p2.x, p1.y - p2.y);
        if (dist < 130) {
          ctx.strokeStyle = `rgba(150,180,220,${1 - dist / 130})`;
          ctx.lineWidth = 0.5;
          ctx.beginPath();
          ctx.moveTo(p1.x, p1.y);
          ctx.lineTo(p2.x, p2.y);
          ctx.stroke();
        }
      }
    }
  }

  function animate() {
    ctx.clearRect(0, 0, w, h);
    particles.forEach(p => {
      p.x += p.vx;
      p.y += p.vy;
      if (p.x < 0 || p.x > w) p.vx *= -1;
      if (p.y < 0 || p.y > h) p.vy *= -1;
      ctx.beginPath();
      ctx.arc(p.x, p.y, p.r, 0, Math.PI * 2);
      ctx.fillStyle = p.color;
      ctx.globalAlpha = 0.8;
      ctx.fill();
    });
    ctx.globalAlpha = 1;
    connectLines();
    requestAnimationFrame(animate);
  }

  resize();
  createParticles();
  animate();
  window.addEventListener('resize', () => { resize(); createParticles(); });
})();

/* ---------- 3D TILT ON CARDS (pointer devices only) ---------- */
(function initTilt() {
  if (window.matchMedia('(hover: none)').matches) return; // skip on touch devices
  const tiltTargets = document.querySelectorAll('.editor-card, .team-card, .wdw-card, .counter-card');

  tiltTargets.forEach(card => {
    let raf = null;
    card.addEventListener('mousemove', (e) => {
      const rect = card.getBoundingClientRect();
      const x = e.clientX - rect.left;
      const y = e.clientY - rect.top;
      const midX = rect.width / 2;
      const midY = rect.height / 2;
      const rotateY = ((x - midX) / midX) * 6;
      const rotateX = ((midY - y) / midY) * 6;

      if (raf) cancelAnimationFrame(raf);
      raf = requestAnimationFrame(() => {
        card.style.transform = `perspective(800px) rotateX(${rotateX}deg) rotateY(${rotateY}deg) translateY(-4px)`;
      });
    });
    card.addEventListener('mouseleave', () => {
      card.style.transform = 'perspective(800px) rotateX(0) rotateY(0) translateY(0)';
    });
  });
})();

/* ---------- MAGNETIC BUTTONS (pointer devices only) ---------- */
(function initMagneticButtons() {
  if (window.matchMedia('(hover: none)').matches) return;
  const magnets = document.querySelectorAll('.btn-glow, .app-btn');

  magnets.forEach(btn => {
    btn.addEventListener('mousemove', (e) => {
      const rect = btn.getBoundingClientRect();
      const x = e.clientX - rect.left - rect.width / 2;
      const y = e.clientY - rect.top - rect.height / 2;
      btn.style.transform = `translate(${x * 0.18}px, ${y * 0.3}px)`;
    });
    btn.addEventListener('mouseleave', () => {
      btn.style.transform = 'translate(0,0)';
    });
  });
})();

/* ---------- GSAP SCROLL-TRIGGERED REVEALS ---------- */
window.addEventListener('load', () => {
  if (!window.gsap || !window.ScrollTrigger) return;
  gsap.registerPlugin(ScrollTrigger);

  /* Hero parallax on logo + title */
  gsap.to('.hero-logo-wrap', {
    y: 60,
    scrollTrigger: { trigger: '.hero', start: 'top top', end: 'bottom top', scrub: 1 }
  });
  gsap.to('#particleCanvas', {
    y: 100,
    scrollTrigger: { trigger: '.hero', start: 'top top', end: 'bottom top', scrub: 1 }
  });

  /* Section title blur-reveal (in addition to AOS, adds a subtle scale-in) */
  gsap.utils.toArray('.section-title').forEach(title => {
    gsap.from(title, {
      scale: 0.94,
      opacity: 0.4,
      duration: 1,
      ease: 'power3.out',
      scrollTrigger: { trigger: title, start: 'top 85%' }
    });
  });

  /* Team & Who-Does-What cards: staggered pop-in for reinforcement */
  gsap.utils.toArray('.wdw-card').forEach((card, i) => {
    gsap.from(card, {
      y: 40,
      opacity: 0,
      duration: 0.8,
      delay: (i % 2) * 0.08,
      ease: 'power2.out',
      scrollTrigger: { trigger: card, start: 'top 90%' }
    });
  });

  /* Editor ring cards subtle float */
  gsap.utils.toArray('.editor-card').forEach((card, i) => {
    gsap.to(card, {
      y: -6,
      duration: 2 + (i % 3) * 0.4,
      repeat: -1,
      yoyo: true,
      ease: 'sine.inOut',
      delay: i * 0.15
    });
  });

  /* Group photo family section fade + scale on entry */
  gsap.from('.group-photo-wrap', {
    scale: 0.92,
    opacity: 0,
    duration: 1.2,
    ease: 'power3.out',
    scrollTrigger: { trigger: '.family-section', start: 'top 75%' }
  });
});
