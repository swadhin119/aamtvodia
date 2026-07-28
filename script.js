/* ======================================================
   AAMTV ODIA MEDIA NETWORK — script.js
   Core UI interactions (non-GSAP)
   ====================================================== */

document.addEventListener('DOMContentLoaded', () => {

  /* ---------- AOS INIT ---------- */
  if (window.AOS) {
    AOS.init({ duration: 900, once: true, offset: 60, easing: 'ease-out-cubic' });
  }

  /* ---------- LOADING SCREEN ---------- */
  const loader = document.getElementById('loader');
  window.addEventListener('load', () => {
    setTimeout(() => loader.classList.add('hide'), 900);
  });
  // Safety fallback in case 'load' fires late
  setTimeout(() => loader && loader.classList.add('hide'), 3500);

  /* ---------- SCROLL PROGRESS BAR ---------- */
  const progressBar = document.getElementById('scrollProgress');
  function updateProgress() {
    const scrollTop = window.scrollY;
    const docHeight = document.documentElement.scrollHeight - window.innerHeight;
    const pct = docHeight > 0 ? (scrollTop / docHeight) * 100 : 0;
    progressBar.style.width = pct + '%';
  }
  document.addEventListener('scroll', updateProgress, { passive: true });
  updateProgress();

  /* ---------- NAVBAR: STICKY + HIDE/SHOW + SHRINK ---------- */
  const nav = document.getElementById('mainNav');
  let lastScroll = 0;
  document.addEventListener('scroll', () => {
    const current = window.scrollY;
    nav.classList.toggle('scrolled', current > 60);

    // Don't hide the navbar while the full-screen mobile menu is open
    const navMenuEl = document.getElementById('navMenu');
    if (!navMenuEl.classList.contains('show')) {
      if (current > lastScroll && current > 200) {
        nav.classList.add('nav-hidden');
      } else {
        nav.classList.remove('nav-hidden');
      }
    }
    lastScroll = current;
  }, { passive: true });

  /* ---------- MOBILE FULL-SCREEN MENU ---------- */
  const navMenu = document.getElementById('navMenu');
  const navOpenBtn = document.getElementById('navOpenBtn');
  const navCloseBtn = document.getElementById('navCloseBtn');

  function openMobileMenu() {
    navMenu.classList.add('show');
    document.body.style.overflow = 'hidden';
  }
  function closeMobileMenu() {
    navMenu.classList.remove('show');
    document.body.style.overflow = '';
  }
  navOpenBtn.addEventListener('click', openMobileMenu);
  navCloseBtn.addEventListener('click', closeMobileMenu);
  // Close the menu whenever a nav link is tapped
  navMenu.querySelectorAll('.nav-link').forEach(link => {
    link.addEventListener('click', closeMobileMenu);
  });

  /* ---------- SCROLLSPY: HIGHLIGHT ACTIVE NAV LINK ---------- */
  const spySections = document.querySelectorAll('section[id], header[id]');
  const spyLinks = document.querySelectorAll('.nav-link[href^="#"]');
  const spyObserver = new IntersectionObserver((entries) => {
    entries.forEach(entry => {
      if (entry.isIntersecting) {
        const id = entry.target.getAttribute('id');
        spyLinks.forEach(link => {
          link.classList.toggle('active', link.getAttribute('href') === `#${id}`);
        });
      }
    });
  }, { rootMargin: '-45% 0px -50% 0px', threshold: 0 });
  spySections.forEach(section => spyObserver.observe(section));

  /* ---------- MOUSE CURSOR GLOW ---------- */
  const glow = document.getElementById('cursorGlow');
  window.addEventListener('mousemove', (e) => {
    glow.style.left = e.clientX + 'px';
    glow.style.top = e.clientY + 'px';
  });

  /* ---------- DARK / LIGHT MODE TOGGLE ---------- */
  const darkToggle = document.getElementById('darkToggle');
  darkToggle.addEventListener('click', () => {
    document.body.classList.toggle('light-mode');
    const icon = darkToggle.querySelector('i');
    icon.classList.toggle('fa-circle-half-stroke');
    icon.classList.toggle('fa-moon');
  });

  /* ---------- TYPING ANIMATION (Odia | English News) ---------- */
  const typedEl = document.getElementById('typedText');
  const phrases = ['Odia | English News', 'ଓଡ଼ିଆ | ଇଂରାଜୀ ସମ୍ବାଦ', '24x7 Digital News Network'];
  let phraseIdx = 0, charIdx = 0, deleting = false;

  function typeLoop() {
    const current = phrases[phraseIdx];
    if (!deleting) {
      charIdx++;
      typedEl.textContent = current.slice(0, charIdx);
      if (charIdx === current.length) {
        deleting = true;
        setTimeout(typeLoop, 1400);
        return;
      }
    } else {
      charIdx--;
      typedEl.textContent = current.slice(0, charIdx);
      if (charIdx === 0) {
        deleting = false;
        phraseIdx = (phraseIdx + 1) % phrases.length;
      }
    }
    setTimeout(typeLoop, deleting ? 40 : 80);
  }
  typeLoop();

  /* ---------- BACK TO TOP BUTTON ---------- */
  const backBtn = document.getElementById('backToTop');
  document.addEventListener('scroll', () => {
    backBtn.classList.toggle('show', window.scrollY > 500);
  }, { passive: true });
  backBtn.addEventListener('click', () => window.scrollTo({ top: 0, behavior: 'smooth' }));

  /* ---------- ANIMATED COUNTERS ---------- */
  const counters = document.querySelectorAll('.counter');
  const counterObserver = new IntersectionObserver((entries) => {
    entries.forEach(entry => {
      if (entry.isIntersecting && !entry.target.dataset.done) {
        entry.target.dataset.done = 'true';
        const target = parseFloat(entry.target.dataset.target);
        let current = 0;
        const step = Math.max(target / 80, 0.5);
        const tick = () => {
          current += step;
          if (current < target) {
            entry.target.textContent = Math.floor(current);
            requestAnimationFrame(tick);
          } else {
            entry.target.textContent = target;
          }
        };
        tick();
        counterObserver.unobserve(entry.target);
      }
    });
  }, { threshold: 0.5 });
  counters.forEach(c => counterObserver.observe(c));

  /* ---------- LIGHTBOX GALLERY ---------- */
  const lightbox = document.getElementById('lightbox');
  const lightboxImg = document.getElementById('lightboxImg');
  const lightboxCaption = document.getElementById('lightboxCaption');
  const lightboxClose = document.getElementById('lightboxClose');

  document.querySelectorAll('.masonry-item img').forEach(img => {
    img.addEventListener('click', () => {
      lightboxImg.src = img.src;
      lightboxCaption.textContent = img.dataset.caption || '';
      lightbox.classList.add('active');
    });
  });
  function closeLightbox() { lightbox.classList.remove('active'); }
  lightboxClose.addEventListener('click', closeLightbox);
  lightbox.addEventListener('click', (e) => { if (e.target === lightbox) closeLightbox(); });
  document.addEventListener('keydown', (e) => { if (e.key === 'Escape') closeLightbox(); });

  /* ---------- CONTACT FORM (front-end only demo submit) ---------- */
  const form = document.getElementById('contactForm');
  const status = document.getElementById('formStatus');
  form.addEventListener('submit', (e) => {
    e.preventDefault();
    status.textContent = 'Sending…';
    setTimeout(() => {
      status.textContent = 'Thank you! Your message has been sent. Our team will contact you soon.';
      form.reset();
    }, 900);
  });

  /* ---------- RIPPLE EFFECT ON BUTTONS ---------- */
  document.querySelectorAll('.btn-glow, .app-btn, #backToTop, .theme-toggle').forEach(btn => {
    btn.addEventListener('click', function (e) {
      const rect = this.getBoundingClientRect();
      const ripple = document.createElement('span');
      const size = Math.max(rect.width, rect.height);
      ripple.style.cssText = `
        position:absolute; border-radius:50%; pointer-events:none;
        width:${size}px; height:${size}px;
        left:${e.clientX - rect.left - size / 2}px; top:${e.clientY - rect.top - size / 2}px;
        background:rgba(255,255,255,.35); transform:scale(0); opacity:1;
        transition:transform .6s ease, opacity .6s ease;
      `;
      this.style.position = this.style.position || 'relative';
      this.style.overflow = 'hidden';
      this.appendChild(ripple);
      requestAnimationFrame(() => {
        ripple.style.transform = 'scale(2.4)';
        ripple.style.opacity = '0';
      });
      setTimeout(() => ripple.remove(), 650);
    });
  });

  /* ---------- SMOOTH SCROLL FOR NAV LINKS (offset for fixed bars) ---------- */
  document.querySelectorAll('a[href^="#"]').forEach(link => {
    link.addEventListener('click', function (e) {
      const targetId = this.getAttribute('href');
      if (targetId.length > 1) {
        const target = document.querySelector(targetId);
        if (target) {
          e.preventDefault();
          const offset = 100;
          const top = target.getBoundingClientRect().top + window.scrollY - offset;
          window.scrollTo({ top, behavior: 'smooth' });
          // Close the full-screen mobile menu if it's open
          if (navMenu.classList.contains('show')) closeMobileMenu();
        }
      }
    });
  });

});