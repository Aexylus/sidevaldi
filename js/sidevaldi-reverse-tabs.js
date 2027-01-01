// Repack Vivaldi's vertical layout without changing native tab order or inline styles.
(() => {
  const sidebar = '#tabs-tabbar-container:is(.left, .right)';
  const bar = sidebar + ' #tabs-container';
  const tab = bar + ' .tab-position';
  const collapseKey = 'sidevaldi.collapsed';
  let collapsed = false;
  // In the collapsed layout the fixed divider already occupies 3px.
  const pinGap = () => collapsed ? 3 : 6;
  const separatorPref = 'vivaldi.tabs.show_separator';
  let showSeparator = true;
  window.vivaldi?.prefs?.get(separatorPref).then(pref => { showSeparator = pref.value; });
  window.vivaldi?.prefs?.onChanged.addListener((path, pref) => {
    if (path === separatorPref) showSeparator = pref.value;
  });
  let container, pins, frame, press, dragging = false;
  const schedule = () => { frame ??= requestAnimationFrame(update); };
  const resize = new ResizeObserver(schedule);
  const layout = new MutationObserver(schedule);
  let pointer, hovered, dropTarget, dropTimer;
  let visualBlocks;

  // Keep the native toolbar buttons and Vivaldi's saved width intact. The UI
  // can remount the footer independently of the tab strip.
  const toggle = document.createElement('div');
  toggle.className = 'button-toolbar sv-toggle';
  // The window script is shared by profiles, but the CSS is profile-specific.
  toggle.style.display = 'none';
  toggle.innerHTML = `<button type="button" aria-controls="tabs-container">
    <svg aria-hidden="true" width="18" height="18" viewBox="0 0 18 18" fill="none"
         stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">
      <rect x="1.75" y="2.75" width="14.5" height="12.5" rx="2"/>
      <path d="M6.25 3v12"/><path class="sv-chevron" d="M12.5 6.5 10 9l2.5 2.5"/>
    </svg>
  </button>`;
  const button = toggle.firstElementChild;
  button.addEventListener('click', () => {
    collapsed = !collapsed;
    schedule();
    chrome.storage.local.set({ [collapseKey]: collapsed });
  });
  // Vivaldi's window.html has no localStorage. Use profile-local extension
  // storage and keep other browser windows in sync.
  chrome.storage.local.get(collapseKey).then(values => {
    collapsed = values[collapseKey] === true;
    schedule();
  });
  chrome.storage.local.onChanged.addListener(changes => {
    if (!(collapseKey in changes)) return;
    collapsed = changes[collapseKey].newValue === true;
    schedule();
  });

  function syncFooter() {
    const root = container?.closest(sidebar);
    const footer = root?.querySelector('#tabs-container .toolbar-tabbar-after');
    if (!footer) {
      toggle.remove();
      return;
    }
    if (toggle.parentElement !== footer) footer.append(toggle);
    root.toggleAttribute('data-sv-collapsed', collapsed);
    const label = collapsed ? 'Expand tab sidebar' : 'Collapse tab sidebar';
    if (button.title !== label) {
      button.title = button.ariaLabel = label;
      button.ariaExpanded = String(!collapsed);
    }
  }

  function setHover(next) {
    if (hovered === next) return;
    hovered?.removeAttribute('data-sv-hover');
    hovered = next;
    hovered?.setAttribute('data-sv-hover', '');
  }

  function clearPointer() {
    pointer = undefined;
    setHover();
  }

  function endDrag() {
    press = undefined;
    showDrop();
    if (dragging) { dragging = false; schedule(); }
  }

  function showDrop(target, mode) {
    // External drags can stop sending dragover without a final dragend here.
    clearTimeout(dropTimer);
    if (target) dropTimer = setTimeout(showDrop, 1000);
    if (target === dropTarget && target?.dataset.svDrop === mode) return;
    dropTarget?.removeAttribute('data-sv-drop');
    dropTarget = target;
    if (target) target.dataset.svDrop = mode;
  }

  // Use the same visual blocks for hit testing and insertion. Accordion
  // members keep their native order, so only the outer edges are gaps.
  function urlTarget(event) {
    const types = event.dataTransfer?.types.map(type => type.toLowerCase());
    if (dragging || !visualBlocks || !container?.contains(event.target) ||
        !types || types.includes('vivaldi/x-tab-entries') ||
        event.target.closest('.is-pinned, .in-pinbox, .pinned-group, .tab.pinned')) return;
    // Chromium advertises Files alongside the link URI for dragged images.
    const hasURI = types.includes('text/uri-list') || types.includes('url');
    if (!hasURI && (types.includes('files') || !types.includes('text/plain'))) return;
    const strip = event.target.closest('.tab-strip');
    if (!strip || strip !== container.querySelector('.tab-strip')) return;

    const y = event.clientY;
    const origin = strip.getBoundingClientRect().top - strip.scrollTop;
    if (!visualBlocks.length) {
      // Vivaldi only renders the separator once a regular tab exists.
      const lastPin = Array.from(strip.querySelectorAll('.tab-position.is-pinned')).at(-1);
      const gap = lastPin ? lastPin.getBoundingClientRect().bottom - origin + (showSeparator ? 18 : 0)
        : pins ? pinGap() : 0;
      return { strip, gap };
    }

    let upper, gap;
    for (const block of visualBlocks) {
      const first = block[0], last = block.at(-1);
      const rect = first.row.getBoundingClientRect();
      const bottom = first === last ? rect.bottom : last.row.getBoundingClientRect().bottom;
      const edge = rect.height / 4;
      if (y < rect.top + edge) {
        if (!upper) gap = rect.top - origin;
        return { strip, gap, anchor: upper || first.wrapper.id, latest: !upper };
      }
      if (y < bottom - edge) {
        const wrapper = event.target.closest('.tab-wrapper');
        if (wrapper) return { wrapper };
      }
      upper = first.wrapper.id;
      gap = bottom - origin;
    }
    return { strip, gap, anchor: upper };
  }

  function previewURL(event) {
    const target = urlTarget(event);
    if (!target) return showDrop();
    clearPointer();
    if (target.wrapper) return showDrop(target.wrapper, 'tab');
    showDrop(target.strip, Math.round(target.gap) + 'px');
    // Vivaldi otherwise activates the tab under the gap after a short hover.
    event.preventDefault();
    event.stopPropagation();
    event.dataTransfer.dropEffect = event.dataTransfer.effectAllowed === 'link' ? 'link' : 'copy';
  }

  // Drag data is protected until drop. Leave searches, files and other
  // non-link payloads to Vivaldi, even when they advertise text/plain.
  function droppedURLs(data) {
    const list = data.getData('text/uri-list') || data.getData('URL');
    const urls = list ? list.split(/\r?\n/).map(s => s.trim()).filter(s => s && !s.startsWith('#'))
      : [data.getData('text/plain').trim()];
    return urls.every(s => /^(https?|ftp|file):\/\//i.test(s) && URL.canParse(s)) ? urls : [];
  }

  async function insertURLs({ anchor, latest }, urls) {
    const tabs = await chrome.tabs.query({ currentWindow: true });
    const metadata = tab => JSON.parse(tab.vivExtData || '{}');
    let neighbor;
    if (anchor) {
      // Regular wrappers have tab-<id>, collapsed stacks tab-<group UUID>.
      const id = anchor.slice(4);
      const member = tabs.find(t => t.id === Number(id));
      const group = member ? metadata(member).group : id;
      const block = group ? tabs.filter(t => metadata(t).group === group) : [member];
      neighbor = latest ? block.at(-1) : block[0];
      if (!neighbor) return;
    }
    const source = neighbor || tabs.find(t => t.active);
    const { windowId } = source;
    const { workspaceId } = metadata(source);
    const index = neighbor ? neighbor.index + (latest ? 1 : 0)
      : (tabs.findLast(t => t.pinned)?.index ?? -1) + 1;
    // Reuse the index so multiple links appear in visual order.
    for (const [i, url] of urls.entries()) {
      await chrome.tabs.create({ windowId, workspaceId, index, url, active: i === 0 });
    }
  }

  function dropURL(event) {
    const target = urlTarget(event);
    endDrag();
    if (!target) return;
    // Native center drops know which member of a stack to navigate. In 8.3
    // a plain-text URL alone can be ignored on an ordinary tab.
    const tabId = Number(target.wrapper?.id.slice(4));
    if (target.wrapper && (!tabId || event.dataTransfer.getData('text/uri-list'))) return;
    const urls = droppedURLs(event.dataTransfer);
    if (!urls.length) return;
    event.preventDefault();
    event.stopPropagation();
    const action = target.wrapper ? chrome.tabs.update(tabId, { url: urls[0] }) : insertURLs(target, urls);
    action.catch(error => console.error('Sidevaldi URL drop failed', error));
  }

  function trackPointer(event) {
    if (dragging || !container?.contains(event.target) || !event.target.closest('.tab-strip')) {
      clearPointer();
      return;
    }
    pointer = [event.clientX, event.clientY];
    if (!hovered?.contains(event.target)) setHover();
  }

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
    if (collapsed) {
      // 28px tiles with a 4px gap. Leave room for the last tile to scroll in.
      pins.forEach(({ row }, i) => positions.set(row, ['svY', i * 32]));
      positions.set(group, ['svHeight', pins.length * 32]);
      return;
    }
    let x = 0;
    for (const pin of pins) {
      positions.set(pin.row, ['svX', x + 2]);
      x += pin.width + 4;
    }
    positions.set(group, ['svWidth', x]);
  }

  function packTabs(strip, groupedPins, positions) {
    const pitch = collapsed ? 27 : 25; // --Height includes the 1px gap.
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
      const part = { row, wrapper, y, height: arrow ? height : pitch };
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
    if (accordion) return;
    if (!blocks.length) return [];
    // Preserve the native offset for vertical pins, including their separator.
    blocks.sort((a, b) => a[0].y - b[0].y);
    let top = groupedPins ? pinGap() : blocks[0][0].y;
    for (const block of blocks.reverse()) {
      for (const part of block) {
        positions.set(part.row, ['svY', top]);
        top += part.height;
      }
    }
    return blocks;
  }

  function update() {
    frame = undefined;
    const next = document.querySelector(bar + ' > .resize');
    if (next !== container) {
      clearPointer();
      showDrop();
      container?.removeEventListener('mouseleave', clearPointer);
      container?.removeEventListener('scroll', clearPointer, true);
      layout.disconnect();
      resize.disconnect();
      container = next;
      if (container) {
        container.addEventListener('mouseleave', clearPointer);
        container.addEventListener('scroll', clearPointer, true);
        resize.observe(container);
        layout.observe(container, { subtree: true, childList: true, attributeFilter: ['class', 'style'] });
      }
    }
    syncFooter();
    const nextPins = container?.querySelector('.pinned-group');
    if (pins !== nextPins) {
      pins?.removeEventListener('wheel', scrollPins);
      pins = nextPins;
      pins?.addEventListener('wheel', scrollPins, { passive: false });
    }
    if (!container) return;
    // Focusing a webview also blurs the UI. Only reset the pointer and drag
    // when Vivaldi reports that the browser window itself has lost focus.
    if (!container.closest('#browser.hasfocus')) {
      clearPointer();
      // An external URL can hover over a background window.
      if (press || dragging) endDrag();
    }
    const positions = new Map();
    const strip = container.querySelector('.tab-strip');
    if (pins) packPins(pins, positions);
    visualBlocks = !dragging && strip && !container.querySelector('.tab-yield-space')
      ? packTabs(strip, positions.has(pins), positions) : undefined;
    for (const el of container.querySelectorAll('[data-sv-y], [data-sv-x], [data-sv-width], [data-sv-height]')) {
      for (const key of ['svY', 'svX', 'svWidth', 'svHeight']) {
        if (key in el.dataset && positions.get(el)?.[0] !== key) delete el.dataset[key];
      }
    }
    for (const [el, [key, value]] of positions) {
      if (el.dataset[key] !== value + 'px') el.dataset[key] = value + 'px';
    }
    // Transformed rows can move under a stationary mouse before :hover catches up.
    // Keep Vivaldi's own close button clickable in the newly occupied slot.
    if (pointer && !dragging) {
      const hit = document.elementFromPoint(...pointer)?.closest('.tab:not(.pinned)');
      setHover(hit && positions.has(hit.closest('.tab-position')) ? hit : undefined);
    }
  }

  function scrollPins(event) {
    if (collapsed || pins.scrollWidth <= pins.clientWidth || event.ctrlKey ||
        !event.deltaY || Math.abs(event.deltaX) > Math.abs(event.deltaY)) return;
    event.preventDefault();
    event.stopPropagation();
    const unit = event.deltaMode === 1 ? 36 : event.deltaMode === 2 ? pins.clientWidth : 1;
    pins.scrollBy({ left: event.deltaY * unit, behavior: 'smooth' });
  }

  // React can replace the whole bar or change its orientation in place.
  new MutationObserver(records => {
    if (!container?.isConnected || !toggle.isConnected || records.some(r => r.target.id === 'browser' ||
        r.target.id === 'tabs-tabbar-container' ||
        r.target.id === 'tabs-container')) schedule();
  }).observe(document, { subtree: true, childList: true, attributeFilter: ['class'] });
  // Internal tab reordering uses mouse events before any native dragstart.
  window.addEventListener('mousedown', e => {
    trackPointer(e);
    if (e.button === 0 && e.target.closest?.(tab))
      press = [e.clientX, e.clientY];
  }, true);
  window.addEventListener('mousemove', e => {
    if (press && !dragging && e.buttons === 1 &&
        Math.hypot(e.clientX - press[0], e.clientY - press[1]) > 5) {
      dragging = true;
      schedule();
    }
    trackPointer(e);
  }, true);
  window.addEventListener('dragstart', e => {
    if (e.target.closest?.(tab)) {
      clearPointer();
      dragging = true;
      schedule();
    }
  }, true);
  for (const type of ['dragenter', 'dragover']) window.addEventListener(type, previewURL, true);
  window.addEventListener('dragleave', e => {
    const strip = dropTarget?.closest('.tab-strip');
    if (strip && !strip.contains(e.relatedTarget)) showDrop();
  }, true);
  window.addEventListener('drop', dropURL, true);
  for (const type of ['mouseup', 'dragend']) window.addEventListener(type, endDrag, true);
  window.addEventListener('blur', () => { showDrop(); schedule(); });
  schedule();
})();
