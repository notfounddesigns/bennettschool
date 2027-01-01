(function () {
  var root = document.documentElement;
  root.classList.add('js');
  var reduce = window.matchMedia('(prefers-reduced-motion: reduce)');

  // Slide-out menu
  var burger = document.querySelector('.burger');
  var drawer = document.getElementById('drawer');
  var scrim = document.querySelector('.scrim');
  var closeBtn = drawer && drawer.querySelector('.drawer-close');
  function setMenu(open) {
    root.classList.toggle('menu-open', open);
    burger.setAttribute('aria-expanded', String(open));
    drawer.inert = !open;
    if (open) { closeBtn.focus({ preventScroll: true }); } else { burger.focus({ preventScroll: true }); }
  }
  if (burger && drawer) {
    drawer.inert = true;
    drawer.querySelectorAll('.stag').forEach(function (el, i) { el.style.setProperty('--i', i); });
    burger.addEventListener('click', function () { setMenu(true); });
    closeBtn.addEventListener('click', function () { setMenu(false); });
    scrim.addEventListener('click', function () { setMenu(false); });
    drawer.addEventListener('click', function (e) {
      if (e.target.closest('a')) { root.classList.remove('menu-open'); burger.setAttribute('aria-expanded', 'false'); drawer.inert = true; }
    });
    document.addEventListener('keydown', function (e) {
      if (e.key === 'Escape' && root.classList.contains('menu-open')) { setMenu(false); }
    });
    window.matchMedia('(min-width: 901px)').addEventListener('change', function (e) {
      if (e.matches && root.classList.contains('menu-open')) { setMenu(false); }
    });
  }

  // Scroll reveal
  var items = [].slice.call(document.querySelectorAll('section h2, section article, section figure, section li, [data-r]'))
    .filter(function (el) { return !el.closest('.marquee') && (!el.closest('.snap') || el.classList.contains('snap')); });
  items.forEach(function (el) {
    el.setAttribute('data-r', '');
    var sibs = [].filter.call(el.parentNode.children, function (c) { return c.tagName === el.tagName; });
    el.style.setProperty('--d', Math.min(sibs.indexOf(el), 4));
  });
  if ('IntersectionObserver' in window && !reduce.matches) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (en) {
        if (en.isIntersecting) { en.target.classList.add('in'); io.unobserve(en.target); }
      });
    }, { rootMargin: '0px 0px -8% 0px', threshold: 0.12 });
    items.forEach(function (el) { io.observe(el); });
  } else {
    items.forEach(function (el) { el.classList.add('in'); });
  }

  // Scroll-linked state, one frame at a time
  var par = [].slice.call(document.querySelectorAll('[data-parallax]'));
  var wide = window.matchMedia('(min-width: 901px)');
  var ticking = false;
  function frame() {
    ticking = false;
    var y = window.scrollY, vh = window.innerHeight;
    root.classList.toggle('scrolled', y > 12);
    root.classList.toggle('past-hero', y > vh * 0.7);
    root.classList.toggle('at-end', y + vh > document.documentElement.scrollHeight - 260);
    if (!reduce.matches && wide.matches) {
      par.forEach(function (el) {
        var r = el.parentNode.getBoundingClientRect();
        var off = (r.top + r.height / 2 - vh / 2) * parseFloat(el.dataset.parallax);
        el.style.transform = 'translate3d(0,' + off.toFixed(1) + 'px,0)';
      });
    } else {
      par.forEach(function (el) { el.style.transform = ''; });
    }
  }
  function onScroll() { if (!ticking) { ticking = true; requestAnimationFrame(frame); } }
  window.addEventListener('scroll', onScroll, { passive: true });
  window.addEventListener('resize', onScroll, { passive: true });
  frame();

  requestAnimationFrame(function () { requestAnimationFrame(function () { root.classList.add('loaded'); }); });
})();
