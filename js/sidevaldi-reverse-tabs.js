// Repack Vivaldi's vertical layout without changing native tab order or inline styles.
(() => {
  const bar = '#tabs-tabbar-container:is(.left, .right) #tabs-container';
  const tab = bar + ' .tab-position';
  const pitch = 25; // --Height in sidevaldi.css includes the 1px gap.
  let container, pins, frame, press, dragging = false;
  const schedule = () => { frame ??= requestAnimationFrame(update); };
  const resize = new ResizeObserver(schedule);
  const layout = new MutationObserver(schedule);

  function pixels(row, name) {
    const value = row.style.getPropertyValue(name).trim();
    return /^-?(?:\d+\.?\d*|\.\d+)px$/.test(value) ? parseFloat(value) : NaN;
  }

  function packPins(group, positions) {
    const pins = Array.from(group.querySelectorAll('.tab-position.is-pinned'), row => ({
      row, x: pixels(row, '--PositionX'), y: pixels(row, '--PositionY'),
      width: pixels(row, '--Width')
    }));
    if (!pins.length || pins.some(p => !Number.isFinite(p.x + p.y + p.width))) return;
    pins.sort((a, b) => a.y - b.y || a.x - b.x);
    let x = 0;
    for (const pin of pins) {
      positions.set(pin.row, ['svX', x + 3]);
      x += pin.width + 6;
    }
    positions.set(group, ['svWidth', x]);
  }

  function packTabs(strip, groupedPins, positions) {
    const blocks = [];
    let accordion;
    for (const row of strip.querySelectorAll('.tab-position')) {
      if (row.closest('.tab-strip') !== strip ||
          row.closest('.is-pinned, .in-pinbox, .separator, #tabs-subcontainer')) continue;
      const arrow = row.matches('.accordion-toggle-arrow');
      const wrapper = row.querySelector('.tab-wrapper');
      if (!arrow && (!wrapper || wrapper.querySelector('.tab.pinned'))) continue;
      const y = pixels(row, '--PositionY'), height = pixels(row, '--Height');
      if (!Number.isFinite(y + height) || height <= 0) return;
      const part = { row, y, height: arrow ? height : pitch };
      // Reverse whole stacks. Within a stack the arrow follows its last member.
      if (arrow) {
        if (!accordion) return;
        accordion.push(part);
        blocks.push(accordion);
        accordion = undefined;
      } else if (wrapper.matches('.accordion, .in-accordion')) {
        (accordion ??= []).push(part);
      } else {
        if (accordion) return;
        blocks.push([part]);
      }
    }
    if (accordion || !blocks.length) return;
    // Preserve the native offset for vertical pins, including their separator.
    blocks.sort((a, b) => a[0].y - b[0].y);
    let top = groupedPins ? 6 : blocks[0][0].y;
    for (const block of blocks.reverse()) {
      for (const part of block) {
        positions.set(part.row, ['svY', top]);
        top += part.height;
      }
    }
  }

  function update() {
    frame = undefined;
    const next = document.querySelector(bar + ' > .resize');
    if (next !== container) {
      layout.disconnect();
      resize.disconnect();
      container = next;
      if (container) {
        resize.observe(container);
        layout.observe(container, { subtree: true, childList: true, attributeFilter: ['class', 'style'] });
      }
    }
    const nextPins = container?.querySelector('.pinned-group');
    if (pins !== nextPins) {
      pins?.removeEventListener('wheel', scrollPins);
      pins = nextPins;
      pins?.addEventListener('wheel', scrollPins, { passive: false });
    }
    if (!container) return;
    const positions = new Map();
    const strip = container.querySelector('.tab-strip');
    if (pins) packPins(pins, positions);
    if (!dragging && strip && !container.querySelector('.tab-yield-space')) {
      packTabs(strip, positions.has(pins), positions);
    }
    for (const el of container.querySelectorAll('[data-sv-y], [data-sv-x], [data-sv-width]')) {
      for (const key of ['svY', 'svX', 'svWidth']) {
        if (key in el.dataset && positions.get(el)?.[0] !== key) delete el.dataset[key];
      }
    }
    for (const [el, [key, value]] of positions) {
      if (el.dataset[key] !== value + 'px') el.dataset[key] = value + 'px';
    }
  }

  function scrollPins(event) {
    if (pins.scrollWidth <= pins.clientWidth || event.ctrlKey ||
        !event.deltaY || Math.abs(event.deltaX) > Math.abs(event.deltaY)) return;
    event.preventDefault();
    event.stopPropagation();
    const unit = event.deltaMode === 1 ? 36 : event.deltaMode === 2 ? pins.clientWidth : 1;
    pins.scrollBy({ left: event.deltaY * unit, behavior: 'smooth' });
  }

  // React can replace the whole bar or change its orientation in place.
  new MutationObserver(records => {
    if (!container?.isConnected || records.some(r => r.target.id === 'browser' ||
        r.target.id === 'tabs-tabbar-container' ||
        r.target.id === 'tabs-container')) schedule();
  }).observe(document, { subtree: true, childList: true, attributeFilter: ['class'] });
  // Internal tab reordering uses mouse events before any native dragstart.
  window.addEventListener('mousedown', e => {
    if (e.button === 0 && e.target.closest?.(tab))
      press = [e.clientX, e.clientY];
  }, true);
  window.addEventListener('mousemove', e => {
    if (press && !dragging && e.buttons === 1 &&
        Math.hypot(e.clientX - press[0], e.clientY - press[1]) > 5) {
      dragging = true;
      schedule();
    }
  }, true);
  window.addEventListener('dragstart', e => {
    if (e.target.closest?.(tab)) {
      dragging = true;
      schedule();
    }
  }, true);
  for (const type of ['mouseup', 'dragend', 'drop', 'blur']) {
    window.addEventListener(type, () => {
      press = undefined;
      if (dragging) { dragging = false; schedule(); }
    }, type !== 'blur');
  }
  schedule();
})();
