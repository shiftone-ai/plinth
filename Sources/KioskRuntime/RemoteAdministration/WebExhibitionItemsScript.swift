let webExhibitionItemsScript = #"""
  const itemLabels = JSON.parse(document.body.dataset.itemLabels);
  const itemKinds = { web: 'Web page', image: 'Image', video: 'Video', hls: 'HLS stream', html: 'HTML document' };
  function itemText(key) { return itemLabels[key] ?? key; }
  function itemFieldKey(field, id) { return `${field}:${id}`; }
  function itemEdit(field, id, value) { return enqueue('/api/draft/edit', { field, id, value }); }
  function itemElement(tag, className) {
    const element = document.createElement(tag);
    if (className) element.className = className;
    return element;
  }
  function itemOptions(select, options) {
    for (const [value, key] of options) {
      const option = document.createElement('option');
      option.value = value; option.textContent = itemText(key); select.append(option);
    }
  }
  function itemAction(key, path, action) {
    const button = itemElement('button', 'secondary');
    button.type = 'button'; button.setAttribute('aria-label', itemText(key));
    button.title = itemText(key); button.addEventListener('click', action);
    const svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg');
    svg.setAttribute('viewBox', '0 0 20 20'); svg.setAttribute('aria-hidden', 'true');
    const icon = document.createElementNS('http://www.w3.org/2000/svg', 'path');
    icon.setAttribute('d', path); icon.setAttribute('fill', 'none');
    icon.setAttribute('stroke', 'currentColor'); icon.setAttribute('stroke-width', '1.8');
    svg.append(icon); button.append(svg); return button;
  }
  function createItemRow(id) {
    const row = itemElement('section', 'exhibition-item');
    row.dataset.id = id;
    const header = itemElement('div', 'item-heading');
    row.heading = document.createElement('h3'); row.heading.id = `item-heading-${id}`;
    row.heading.tabIndex = -1;
    row.setAttribute('aria-labelledby', row.heading.id);
    const actions = itemElement('div', 'item-actions');
    row.up = itemAction('Move item up', 'M4 12l6-6 6 6', () => itemEdit('moveItem', id, row.current.index - 1));
    row.down = itemAction('Move item down', 'M4 8l6 6 6-6', () => itemEdit('moveItem', id, row.current.index + 1));
    const remove = itemAction('Remove item', 'M4 5h12M8 5V3h4v2M6 5v12h8V5M9 8v6m2-6v6', () => itemEdit('removeItem', id, null));
    actions.append(row.up, row.down, remove); header.append(row.heading, actions); row.append(header);
    const kindLabel = document.createElement('label');
    kindLabel.textContent = itemText('Content type'); kindLabel.htmlFor = `item-kind-${id}`;
    row.kindInput = document.createElement('select'); row.kindInput.id = kindLabel.htmlFor;
    itemOptions(row.kindInput, Object.entries(itemKinds));
    row.kindInput.addEventListener('change', () => itemEdit('itemKind', id, row.kindInput.value));
    row.contentBox = document.createElement('div');
    const advanceLabel = document.createElement('label');
    advanceLabel.textContent = itemText('Advance'); advanceLabel.htmlFor = `item-advance-${id}`;
    row.advanceInput = document.createElement('select'); row.advanceInput.id = advanceLabel.htmlFor;
    row.advanceInput.addEventListener('change', () => {
      const mode = row.advanceInput.value;
      const value = mode === 'after' ? { kind: 'after', seconds: 5 }
        : mode === 'limitedVideo' ? { kind: 'videoEnd', seconds: 5 } : { kind: mode };
      itemEdit('itemAdvance', id, value);
    });
    row.timedLabel = itemElement('label', 'check');
    row.timedAdvance = document.createElement('input'); row.timedAdvance.type = 'checkbox';
    row.timedAdvance.id = `item-timed-advance-${id}`;
    row.timedAdvance.addEventListener('change', () => itemEdit('itemAdvance', id,
      row.timedAdvance.checked ? { kind: 'after', seconds: 5 } : { kind: 'stay' }));
    row.timedLabel.append(row.timedAdvance, document.createTextNode(itemText('Switch after a duration')));
    row.advanceLabel = advanceLabel;
    row.durationBox = document.createElement('div');
    row.durationLabel = document.createElement('label'); row.durationLabel.htmlFor = `item-duration-${id}`;
    row.durationInput = document.createElement('input'); row.durationInput.type = 'text';
    row.durationInput.inputMode = 'decimal'; row.durationInput.id = row.durationLabel.htmlFor;
    row.durationInput.addEventListener('change', () => itemEdit('itemDurationText', id, row.durationInput.value));
    row.durationBox.append(row.durationLabel, row.durationInput);
    row.errors = itemElement('ul', 'item-errors'); row.errors.setAttribute('aria-live', 'polite');
    row.append(kindLabel, row.kindInput, row.contentBox, advanceLabel, row.advanceInput,
      row.timedLabel, row.durationBox, row.errors);
    return row;
  }
  function setItemValue(input, field, id, value) {
    if (!editing(itemFieldKey(field, id), input)) input.value = value;
  }
  function renderItemRow(row, props) {
    const item = props.item; const id = item.id;
    row.current = props;
    row.heading.textContent = `${props.index + 1} ${itemText(itemKinds[item.kind])}`;
    row.up.disabled = props.index === 0; row.down.disabled = props.index === props.count - 1;
    setItemValue(row.kindInput, 'itemKind', id, item.kind);
    if (row.renderedKind !== item.kind) {
      row.renderedKind = item.kind;
      row.contentLabel = document.createElement('label');
      row.contentLabel.textContent = itemText(item.kind === 'html' ? 'HTML document' : 'Content URL');
      row.contentInput = document.createElement(item.kind === 'html' ? 'textarea' : 'input');
      if (item.kind !== 'html') { row.contentInput.type = 'url'; row.contentInput.autocomplete = 'off'; }
      row.contentInput.spellcheck = false;
      row.contentInput.addEventListener('change', () => itemEdit('itemContent', id, row.contentInput.value));
      row.contentBox.replaceChildren(row.contentLabel, row.contentInput);
      if (item.kind === 'html') {
        const restriction = itemElement('p', 'item-restriction');
        restriction.textContent = itemText('External resources are blocked'); row.contentBox.append(restriction);
      }
      row.advanceInput.replaceChildren();
      itemOptions(row.advanceInput, item.kind === 'video'
        ? [['videoEnd', 'At playback end'], ['limitedVideo', 'Limit playback time']]
        : [['stay', 'Keep displaying'], ['after', 'After a duration']]);
    }
    row.contentInput.id = props.index === 0 && item.kind === 'web' ? 'edit-start-url' : `item-content-${id}`;
    row.contentLabel.htmlFor = row.contentInput.id;
    setItemValue(row.contentInput, 'itemContent', id, item.content);
    const hasDuration = item.advance.seconds !== undefined && item.advance.seconds !== null;
    const mode = item.advance.kind === 'videoEnd' && hasDuration ? 'limitedVideo' : item.advance.kind;
    setItemValue(row.advanceInput, 'itemAdvance', id, mode);
    row.advanceLabel.hidden = row.advanceInput.hidden = item.kind !== 'video';
    row.timedLabel.hidden = item.kind === 'video' || props.count > 1;
    if (!editing(itemFieldKey('itemAdvance', id), row.timedAdvance)) {
      row.timedAdvance.checked = item.advance.kind === 'after';
    }
    row.durationBox.hidden = !hasDuration;
    row.durationLabel.textContent = itemText(item.kind === 'video' ? 'Maximum seconds' : 'Display seconds');
    setItemValue(row.durationInput, 'itemDurationText', id, props.durationText);
    row.errors.replaceChildren();
    for (const key of props.validationKeys) {
      const error = document.createElement('li'); error.textContent = itemText(key); row.errors.append(error);
    }
  }
  function renderExhibitionItems(items) {
    const container = document.querySelector('#edit-items');
    const focused = document.activeElement;
    const focusedRow = focused?.closest('.exhibition-item');
    const focusedIndex = [...container.children].indexOf(focusedRow);
    const existing = new Map([...container.children].map(row => [row.dataset.id, row]));
    const ids = new Set(items.map(props => props.item.id));
    for (const row of [...container.children]) if (!ids.has(row.dataset.id)) row.remove();
    for (const [index, props] of items.entries()) {
      const row = existing.get(props.item.id) ?? createItemRow(props.item.id);
      renderItemRow(row, props);
      // A refresh must keep the focused input in place. Move a row only after an actual reorder.
      if (container.children[index] !== row) container.insertBefore(row, container.children[index] ?? null);
    }
    if (focusedIndex >= 0 && document.activeElement !== focused) {
      // insertBefore detaches the active element. Preserve the current control whenever it
      // remains enabled; at a boundary, announce the moved item instead of focusing BODY.
      const target = focused.isConnected && !focused.disabled ? focused
        : focusedRow.isConnected ? focusedRow.heading
        : container.children[Math.min(focusedIndex, container.children.length - 1)]?.heading
          ?? document.querySelector('#add-item');
      target.focus({ preventScroll: true });
      target.scrollIntoView({ block: 'nearest', inline: 'nearest' });
    }
  }
  function renderSavedExhibitionItems(items) {
    const list = document.createElement('ol');
    for (const item of items) {
      const entry = itemElement('li', 'saved-item');
      const kind = document.createElement('strong'); kind.textContent = itemText(itemKinds[item.kind]);
      const content = document.createElement('p'); content.textContent = item.content.slice(0, 200);
      const advance = document.createElement('p');
      advance.textContent = item.advance.kind === 'stay' ? itemText('Keep displaying')
        : item.advance.kind === 'videoEnd' ? itemText('At playback end')
        : `${itemText('Display seconds')} ${item.advance.seconds}`;
      entry.append(kind, content, advance);
      if (item.advance.kind === 'videoEnd' && item.advance.seconds !== undefined) {
        const maximum = document.createElement('p');
        maximum.textContent = `${itemText('Maximum seconds')} ${item.advance.seconds}`; entry.append(maximum);
      }
      list.append(entry);
    }
    document.querySelector('#start-url').replaceChildren(list);
  }
  document.querySelector('#add-item').addEventListener('click', () =>
    enqueue('/api/draft/edit', { field: 'addItem', value: document.querySelector('#new-item-kind').value }));
  """#
