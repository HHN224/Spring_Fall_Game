/* ============================================================================
   编辑器 UI / 绘制 / 试玩 / 导出
   ========================================================================== */

const cv = document.getElementById('cv');
const ctx = cv.getContext('2d');
let view = {ox:0, oy:0, scale:1};
const PHYSICS_STEP = 1/240;
const KEYS = {};
let drag = null;
let sim = null, rafId = null, lastTime = 0, acc = 0, editedRoom = 0, teleAt = 0;

/* ── 视图 ── */
function fitView(){
  const wrap = document.getElementById('canvasWrap');
  const w = wrap.clientWidth, h = wrap.clientHeight;
  if (!w || !h) return;
  const dpr = window.devicePixelRatio || 1;
  cv.width = Math.round(w*dpr); cv.height = Math.round(h*dpr);
  ctx.setTransform(dpr,0,0,dpr,0,0);
  const room = proj.rooms[activeRoom];
  const roomW = room.cols*CELL, roomH = room.rows*CELL;
  const scale = Math.min(Math.max(1, w-48)/roomW, Math.max(1, h-84)/roomH, 2.0);
  view.scale = scale;
  view.ox = w/2 - roomW*scale/2;
  view.oy = h/2 - (roomY0(activeRoom) + room.rows*0.5)*CELL*scale;
  const grid = document.getElementById('canvasGrid');
  if (grid) grid.textContent = `${room.cols} × ${room.rows} 格 · ${CELL} px/格 · 房间 ${activeRoom+1}/${proj.rooms.length}`;
}
function w2s(x,y){ return [x*view.scale+view.ox, y*view.scale+view.oy]; }
function s2w(x,y){ return [(x-view.ox)/view.scale, (y-view.oy)/view.scale]; }
function cellAt(sx,sy){
  const [wx,wy] = s2w(sx,sy);
  return {cx:Math.floor(wx/CELL), cy:Math.floor(wy/CELL - roomY0(0))};
}
function locateRow(cy){
  const offs = roomOffsets();
  for (let i = 0; i < proj.rooms.length; i++){
    const top = offs[i], bottom = top + proj.rooms[i].rows;
    if (cy >= top && cy < bottom + (i < proj.rooms.length-1 ? 2 : 0))
      return cy < bottom ? {room:i, cy:cy-top} : null;
  }
  return null;
}

/* ── 交互 ── */
cv.addEventListener('mousedown', e => {
  if (playing){ e.preventDefault(); return; }
  const r = cv.getBoundingClientRect();
  const sx = e.clientX-r.left, sy = e.clientY-r.top;
  const cell = cellAt(sx,sy);
  if (e.button === 2){ eraseAt(sx,sy); return; }
  if (e.button !== 0) return;
  if (brush){
    drag = {mode:'paint', from:cell, cur:cell};
  } else {
    const hit = pickEntity(sx,sy);
    selected = hit;
    if (hit) drag = {mode:'move', grab:cell, orig:{cx:hit.entity.cx, cy:hit.entity.cy}, hit};
    renderInspector();
  }
});
cv.addEventListener('mousemove', e => {
  if (playing) return;
  const r = cv.getBoundingClientRect();
  const cell = cellAt(e.clientX-r.left, e.clientY-r.top);
  if (drag){
    if (drag.mode === 'paint') drag.cur = cell;
    else if (drag.mode === 'move'){
      const {entity, room} = drag.hit;
      const e2 = drag.hit.entity;
      entity.cx = clamp(drag.orig.cx + cell.cx - drag.grab.cx, 0, room.cols - e2.cw);
      entity.cy = clamp(drag.orig.cy + cell.cy - drag.grab.cy, 0, room.rows - e2.ch);
    }
  }
  cv._hover = cell;
});
window.addEventListener('mouseup', () => {
  if (playing){ drag = null; return; }
  if (drag && drag.mode === 'paint') commitPaint(drag.from, drag.cur);
  else if (drag && drag.mode === 'move'){ autosave(); renderInspector(); }
  drag = null;
});
cv.addEventListener('contextmenu', e => e.preventDefault());

function pickEntity(sx,sy){
  const [wx,wy] = s2w(sx,sy);
  const room = proj.rooms[activeRoom];
  for (let j = room.entities.length-1; j >= 0; j--){
    const e = room.entities[j];
    const r = entityRect(e, activeRoom);
    if (wx >= r.x && wx < r.x+r.w && wy >= r.y && wy < r.y+r.h)
      return {room, roomIdx:activeRoom, index:j, entity:e};
  }
  return null;
}
function eraseAt(sx,sy){
  const hit = pickEntity(sx,sy);
  if (hit) deleteSelected(hit);
}
function deleteSelected(hit = selected){
  if (!hit) return;
  hit.room.entities.splice(hit.index,1);
  selected = null;
  autosave(); renderInspector();
}
function commitPaint(from, to){
  const def = KINDS[brush];
  const room = proj.rooms[activeRoom];
  const cx1 = Math.min(from.cx,to.cx), cx2 = Math.max(from.cx,to.cx);
  const cy1 = Math.min(from.cy,to.cy), cy2 = Math.max(from.cy,to.cy);
  let cw = cx2-cx1+1, ch = cy2-cy1+1;
  if (def.thin || def.strip) ch = 1;
  if (def.single){ cw = 1; ch = 1; }
  if (cw === 1 && ch === 1 && def.defCells && !def.fixed){
    cw = def.defCells[0]; ch = def.defCells[1];
    if (def.thin || def.strip) ch = 1;
  }
  const cy = cy1 - roomY0(activeRoom);
  if (cx1 < 0 || cy < 0 || cx1+cw > room.cols || cy+ch > room.rows){
    flash('请摆放在当前房间的网格内');
    return;
  }
  const params = JSON.parse(JSON.stringify(DEFAULT_PARAMS[brush]));
  if (brush === 'arc'){
    let r;
    if (cw <= 1 && ch <= 1) r = Number(params.radius_cells) || 4;
    else if (Number(params.shape) === 1) r = Math.max(1, Math.min(Math.floor(cw/2), ch));
    else r = Math.max(1, Math.min(cw, ch));
    const maxR = Number(params.shape) === 1
      ? Math.min(Math.floor((room.cols-cx1)/2), room.rows-cy)
      : Math.min(room.cols-cx1, room.rows-cy);
    params.radius_cells = clamp(r, 1, Math.max(1,maxR));
    cw = Number(params.shape) === 1 ? params.radius_cells*2 : params.radius_cells;
    ch = params.radius_cells;
  }
  const e = {type:brush, cx:cx1, cy, cw, ch, params};
  if (e.type === 'spawn') room.entities = room.entities.filter(o => o.type !== 'spawn');
  room.entities.push(e);
  selected = {room, roomIdx:activeRoom, index:room.entities.length-1, entity:e};
  autosave(); renderInspector();
}

/* ── 左栏：积木 ── */
function renderBrushPanel(){
  const el = document.getElementById('brushPanel');
  let html = '<div class="paramGroup"><h4>工具</h4>';
  html += `<button class="brush ${brush===null?'active':''}" data-brush=""><span class="swatch" style="background:#e2f0ef"></span><span class="bname">选择 / 移动</span><span class="bdesc">右键删除</span></button></div>`;
  const groups = {terrain:'地形', comp:'地图组件'};
  for (const [gid,gname] of Object.entries(groups)){
    html += `<div class="paramGroup"><h4>${gname}</h4>`;
    for (const [id,def] of Object.entries(KINDS)){
      if (def.group !== gid) continue;
      const isNew = (id === 'arc' || id === 'talk');
      html += `<button class="brush ${brush===id?'active':''}" data-brush="${id}" title="${def.desc||''}">
        <span class="swatch" style="background:${def.sw}"></span>
        <span class="bname">${def.name}${isNew?'<span class="tag new">新</span>':''}</span>
        <span class="bdesc">${def.desc||''}</span></button>`;
    }
    html += '</div>';
  }
  el.innerHTML = html;
  el.querySelectorAll('.brush').forEach(b => b.addEventListener('click', () => {
    brush = b.dataset.brush || null;
    if (brush) setToolTab('brush');
    renderBrushPanel(); setCursor();
  }));
}
function setCursor(){
  cv.style.cursor = !playing && brush ? 'crosshair' : 'default';
  const tool = document.getElementById('canvasTool');
  if (tool) tool.textContent = brush
    ? `拖拽摆放 · ${KINDS[brush].name}${brush==='arc'?'（拖出的框决定半径）':''}`
    : '选择 / 拖动积木 · 右键删除 · Del 删除 · Ctrl+D 复制';
  const grid = document.getElementById('canvasGrid');
  if (grid){
    const room = proj.rooms[activeRoom];
    grid.textContent = `${room.cols} × ${room.rows} 格 · ${CELL} px/格 · 房间 ${activeRoom+1}/${proj.rooms.length}`;
  }
}

/* ── 左栏：参数 ── */
function renderParamsPanel(){
  const el = document.getElementById('paramsPanel');
  const groups = ['角色尺寸','跳跃与分体','弹簧与重力','移动'];
  el.innerHTML = `
    <section class="tuningCard" aria-label="手感预览">
      <canvas id="shapePreview" width="460" height="190" role="img" aria-label="头脚圆形与弹簧间距预览"></canvas>
      <div class="noteLine" id="jumpMessage">物理参数只影响网页预览；导出的场景读取游戏自己的 player.tscn / coil_rig.gd。</div>
    </section>
    <div id="paramFields">${groups.map(group => `
      <details class="paramGroup" ${['角色尺寸','跳跃与分体'].includes(group)?'open':''}>
        <summary>${group}</summary>
        ${TUNING.filter(s=>s.group===group).map(s => `
          <div class="paramRow">
            <label for="t-${s.k}" title="${escapeHtml(s.note||'')}">${s.label}</label>
            <input type="range" data-tp="${s.k}" aria-label="${s.label}滑杆" min="${s.min}" max="${s.max}" step="${s.step}" value="${proj.tuning[s.k]}">
            <input type="number" id="t-${s.k}" data-tn="${s.k}" min="${s.min}" max="${s.max}" step="${s.step}" value="${proj.tuning[s.k]}">
            <span class="unit">${s.unit||''}</span>
          </div>`).join('')}
      </details>`).join('')}
      <details class="paramGroup" open><summary>派生值与测量</summary><div id="metrics"></div></details></div>`;
  for (const inp of el.querySelectorAll('[data-tp], [data-tn]')){
    const key = inp.dataset.tp || inp.dataset.tn;
    const update = () => { if (Number.isFinite(inp.valueAsNumber)) setTuning(key, inp.valueAsNumber, inp); };
    inp.addEventListener('input', update);
    inp.addEventListener('change', () => { inp.value = proj.tuning[key]; });
  }
  updateMetrics();
}
function setTuning(key, value, source){
  const s = TUNING.find(item => item.k === key);
  const t = proj.tuning;
  t[key] = clamp(key === 'cellSize' ? Math.round(value) : value, s.min, s.max);
  t.crouchHeight = Math.max(t.crouchHeight, t.headRadius+t.footRadius+1);
  for (const inp of document.querySelectorAll('[data-tp], [data-tn]')){
    if (inp !== source) inp.value = t[inp.dataset.tp || inp.dataset.tn];
  }
  autosave(); updateMetrics();
  if (playing && sim){
    const room = activeRoom;
    sim = new Sim();
    sim.build();
    sim.startAt(room);
  }
}
function setToolTab(which){
  document.getElementById('tabBrush').classList.toggle('active', which==='brush');
  document.getElementById('tabParams').classList.toggle('active', which==='params');
  document.getElementById('brushPanel').style.display = which==='brush' ? '' : 'none';
  document.getElementById('paramsPanel').style.display = which==='params' ? '' : 'none';
}
document.getElementById('tabBrush').addEventListener('click', ()=>setToolTab('brush'));
document.getElementById('tabParams').addEventListener('click', ()=>setToolTab('params'));

/* ── 房间条 ── */
function renderRoomBar(){
  const bar = document.getElementById('roomBar');
  let html = '';
  proj.rooms.forEach((r,i) => {
    html += `<button class="roomTab ${i===activeRoom?'active':''}" data-ri="${i}">${i+1}·${escapeHtml(r.title || ('房间'+(i+1)))}</button>`;
  });
  html += `<button class="miniBtn" id="addRoom">＋ 房间</button>`;
  html += `<button class="miniBtn" id="dupRoom">复制本房</button>`;
  html += `<button class="miniBtn danger" id="delRoom">删除本房</button>`;
  bar.innerHTML = html;
  for (const b of bar.querySelectorAll('button')) b.disabled = playing;
  bar.querySelectorAll('.roomTab').forEach(t => t.addEventListener('click', () => {
    activeRoom = Number(t.dataset.ri); selected = null;
    renderRoomBar(); renderInspector(); fitView();
  }));
  bar.querySelector('#addRoom').addEventListener('click', () => {
    proj.rooms.push(newRoom('房间'+(proj.rooms.length+1)));
    activeRoom = proj.rooms.length-1; selected = null;
    autosave(); renderRoomBar(); renderInspector(); fitView();
  });
  bar.querySelector('#dupRoom').addEventListener('click', () => {
    const copy = JSON.parse(JSON.stringify(proj.rooms[activeRoom]));
    copy.title = (copy.title || '房间') + '·副本';
    proj.rooms.splice(activeRoom+1,0,copy);
    activeRoom += 1; selected = null;
    autosave(); renderRoomBar(); renderInspector(); fitView();
  });
  bar.querySelector('#delRoom').addEventListener('click', () => {
    if (proj.rooms.length <= 1){ flash('至少要留一个房间'); return; }
    proj.rooms.splice(activeRoom,1);
    activeRoom = Math.min(activeRoom, proj.rooms.length-1); selected = null;
    autosave(); renderRoomBar(); renderInspector(); fitView();
  });
}

/* ── 右栏：检查器 ── */
function renderInspector(){
  const el = document.getElementById('inspector');
  if (playing){
    el.innerHTML = `<div class="title">正在试玩</div>
      <div class="insNote"><b>${escapeHtml(proj.rooms[activeRoom].title||'')}</b><br>
      网页试玩按 240 Hz 跑 rig 的同一套物理。左栏「参数」可实时重开并看到差异。</div>
      <div class="hintBtns"><button id="restartPlay">重生 · R</button>
      <button id="restartFull">整关重置 · Shift+R</button></div>
      <div class="sectionTitle">当前状态</div><div id="playState" class="insNote"></div>`;
    el.querySelector('#restartPlay').addEventListener('click',()=>{ sim.respawn(false); cv.focus(); });
    el.querySelector('#restartFull').addEventListener('click',()=>{ sim.respawn(true); cv.focus(); });
    return;
  }
  let html = '';
  if (selected && selected.room.entities[selected.index]){
    const e = selected.room.entities[selected.index];
    const def = KINDS[e.type];
    const room = selected.room;
    html += `<div class="title">${def.name}${e.type==='arc'||e.type==='talk'?'<span class="tag new">新</span>':''}</div>`;
    if (def.fixed){
      html += `<div class="insRow"><label>占格</label><span class="tag">${e.cw} × ${e.ch}</span><span class="insNote" style="margin:0;padding:2px 6px">半径模式</span></div>`;
    } else {
      html += `<div class="insRow"><label>格数 宽×高</label>
        <input type="number" data-e="cw" value="${e.cw}" min="1" max="160" style="width:58px">
        <input type="number" data-e="ch" value="${e.ch}" min="1" max="120" style="width:58px"></div>`;
    }
    if (def.thin || def.strip) html += `<div class="insNote">薄条组件：高度只有一条碰撞条（地形 24 px，组件 ${def.strip||24} px），格子高按 1 处理。</div>`;
    if (e.type === 'spawn') html += `<div class="insNote">出生点标记指向<b>地板那一格</b>：脚底会落在这个格子的上沿。</div>`;
    for (const pd of def.params || []) html += renderParamInput(e, pd);
    const canChannel = ['breakable','impact_plate','conveyor','piston'].includes(e.type);
    if (canChannel){
      html += `<div class="insRow"><label>通道</label><input type="text" data-e="channel" value="${escapeHtml(e.params.channel||'')}" style="width:120px"></div>`;
    }
    if (def.scene){
      html += `<div class="insRow"><label>启用</label><input type="checkbox" data-e="active" ${e.params.active!==false?'checked':''}></div>`;
    }
    html += `<div class="hintBtns">
      <button class="danger" id="insDel">删除 (Del)</button>
      <button id="insDup">复制 (Ctrl+D)</button></div>`;
  } else {
    const r = proj.rooms[activeRoom];
    html += `<div class="title">房间 ${activeRoom+1} · ${escapeHtml(r.title||'')}</div>`;
    html += `<div class="insRow"><label>房间名</label><input type="text" data-r="title" value="${escapeHtml(r.title||'')}"></div>`;
    html += `<div class="insRow"><label>提示文本</label><input type="text" data-r="hint" value="${escapeHtml(r.hint||'')}"></div>`;
    html += `<div class="insRow"><label>宽(格)</label><input type="number" data-r="cols" value="${r.cols}" min="8" max="160" style="width:56px"></div>`;
    html += `<div class="insRow"><label>高(格)</label><input type="number" data-r="rows" value="${r.rows}" min="6" max="120" style="width:56px"></div>`;
    html += `<div class="insRow"><label>Godot 镜头</label><select data-r="cameraMode">
      ${['跟随玩家','固定取景','整间房','整关'].map((n,i)=>`<option value="${i}" ${r.cameraMode===i?'selected':''}>${n}</option>`).join('')}
      </select></div>`;
    html += `<div class="insNote">网格固定 <b>${CELL} px</b>（项目常量）。<br>
      · 左栏选积木后在画布上<b>拖拽</b>摆放<br>
      · 右键 = 删除；选中后拖动 = 移动<br>
      · Del 删除 / Ctrl+D 复制<br>
      · 新组件：<b>圆弧轨道</b>、<b>对话点</b></div>
      <div class="sectionTitle">操作提示</div>
      <div class="insNote">按顺序砸穿闸门后，踩上回收站通关。<br>
      试玩：A/D 移动，S 蓄力，C 收杆，Space 小跳，F 分体，E 对话，R 重生。</div>`;
  }
  el.innerHTML = html;
  bindInspector(el);
}
function renderParamInput(e, pd){
  const value = e.params[pd.k] !== undefined ? e.params[pd.k] : pd.def;
  if (pd.type === 'enum'){
    return `<div class="insRow"><label>${pd.label}</label><select data-p="${pd.k}">
      ${pd.opts.map((o,i)=>`<option value="${i}" ${Number(value)===i?'selected':''}>${o}</option>`).join('')}</select></div>`;
  }
  if (pd.type === 'bool'){
    return `<div class="insRow"><label>${pd.label}</label><input type="checkbox" data-p="${pd.k}" ${value?'checked':''}></div>`;
  }
  if (pd.type === 'textarea'){
    return `<div class="insRow" style="align-items:flex-start"><label>${pd.label}</label>
      <textarea data-p="${pd.k}" style="min-height:76px">${escapeHtml(value??'')}</textarea></div>`;
  }
  if (pd.type === 'text'){
    return `<div class="insRow"><label>${pd.label}</label><input type="text" data-p="${pd.k}" value="${escapeHtml(value??'')}" style="width:126px"></div>`;
  }
  return `<div class="insRow"><label>${pd.label}</label>
    <input type="number" data-p="${pd.k}" value="${value}" min="${pd.min}" max="${pd.max}" step="${pd.step}" style="width:80px">
    ${['threshold','break_energy','side_threshold'].includes(pd.k)?'<span class="unit" style="color:var(--muted);font-size:10px">能量</span>':''}</div>`;
}
function bindInspector(el){
  el.querySelectorAll('[data-e]').forEach(inp => {
    const key = inp.dataset.e;
    const event = (inp.type === 'text' || inp.tagName === 'TEXTAREA') ? 'input' : 'change';
    inp.addEventListener(event, () => {
      if (!selected) return;
      const room = selected.room;
      const e = room.entities[selected.index];
      if (key === 'cw' || key === 'ch'){
        let value = Math.max(1, parseInt(inp.value)||1);
        if (key === 'cw') value = Math.min(value, room.cols - e.cx);
        else value = Math.min(value, room.rows - e.cy);
        if ((KINDS[e.type].thin || KINDS[e.type].strip) && key === 'ch') value = 1;
        e[key] = value;
      } else if (key === 'active'){
        e.params.active = inp.checked;
      } else {
        e.params[key] = inp.value;
      }
      autosave();
    });
  });
  el.querySelectorAll('[data-p]').forEach(inp => {
    const key = inp.dataset.p;
    const event = (inp.type === 'checkbox' || inp.tagName === 'SELECT') ? 'change' : 'input';
    inp.addEventListener(event, () => {
      if (!selected) return;
      const room = selected.room;
      const e = room.entities[selected.index];
      const pd = (KINDS[e.type].params||[]).find(p=>p.k===key);
      if (inp.type === 'checkbox') e.params[key] = inp.checked;
      else if (inp.type === 'number'){
        const value = parseFloat(inp.value);
        if (Number.isFinite(value)) e.params[key] = clamp(value, pd?pd.min:-1e9, pd?pd.max:1e9);
      } else e.params[key] = pd?.type === 'enum' ? Number(inp.value) : inp.value;
      if (e.type === 'arc' && (key === 'shape' || key === 'radius_cells')){
        let r = clamp(Math.round(Number(e.params.radius_cells)||4), 1, 32);
        if (Number(e.params.shape) === 1) r = Math.min(r, Math.floor((room.cols-e.cx)/2), room.rows-e.cy);
        else r = Math.min(r, room.cols-e.cx, room.rows-e.cy);
        e.params.radius_cells = Math.max(1,r);
        syncArcCells(e);
        renderInspector();
        return;
      }
      autosave();
      if (e.type === 'arc') syncArcCells(e);
    });
  });
  el.querySelectorAll('[data-r]').forEach(inp => {
    const key = inp.dataset.r;
    inp.addEventListener(key === 'title' || key === 'hint' ? 'input' : 'change', () => {
      const r = proj.rooms[activeRoom];
      if (key === 'cols' || key === 'rows'){
        if (!Number.isFinite(inp.valueAsNumber)) return;
        r[key] = clamp(Math.round(inp.valueAsNumber), Number(inp.min), Number(inp.max));
        inp.value = r[key];
        for (const e of r.entities){
          e.cx = Math.min(e.cx, r.cols-1);
          e.cy = Math.min(e.cy, r.rows-1);
          e.cw = Math.min(e.cw, r.cols-e.cx);
          e.ch = Math.min(e.ch, r.rows-e.cy);
          if (e.type === 'arc'){
            let radius = e.params.radius_cells;
            radius = Number(e.params.shape)===1
              ? Math.min(radius, Math.floor((r.cols-e.cx)/2), r.rows-e.cy)
              : Math.min(radius, r.cols-e.cx, r.rows-e.cy);
            e.params.radius_cells = Math.max(1,radius);
            syncArcCells(e);
          }
        }
        fitView();
      } else if (key === 'cameraMode') r[key] = Number(inp.value);
      else r[key] = inp.value;
      autosave(); renderRoomBar();
    });
  });
  const del = el.querySelector('#insDel');
  if (del) del.addEventListener('click', ()=>deleteSelected());
  const dup = el.querySelector('#insDup');
  if (dup) dup.addEventListener('click', duplicateSelected);
}
function duplicateSelected(){
  if (!selected) return;
  const room = selected.room;
  const e = JSON.parse(JSON.stringify(selected.room.entities[selected.index]));
  const offset = e.type === 'arc' ? e.cw : 1;
  e.cx = Math.min(e.cx + offset, room.cols - e.cw);
  e.cy = Math.min(e.cy, room.rows - e.ch);
  if (e.type === 'spawn'){
    room.entities = room.entities.filter(o=>o.type!=='spawn');
  }
  room.entities.push(e);
  selected = {room, roomIdx:activeRoom, index:room.entities.length-1, entity:e};
  autosave(); renderInspector();
}
function flash(msg){
  const t = document.getElementById('saveState');
  if (!t) return;
  t.textContent = msg; t.style.color = 'var(--amber)';
  setTimeout(()=>{ t.style.color=''; t.textContent='已自动保存'; }, 2400);
}

/* ============================================================================
   绘制：编辑态
   ========================================================================== */
function drawEditor(){
  const w = cv.width/(window.devicePixelRatio||1), h = cv.height/(window.devicePixelRatio||1);
  ctx.clearRect(0,0,w,h);
  ctx.fillStyle = '#080f17'; ctx.fillRect(0,0,w,h);
  const s = view.scale, offs = roomOffsets();
  proj.rooms.forEach((room,i) => {
    const [rx,ry] = w2s(0, offs[i]*CELL);
    const rw = room.cols*CELL*s, rh = room.rows*CELL*s;
    ctx.fillStyle = i===activeRoom ? '#0c1926' : '#0a141d';
    ctx.fillRect(rx,ry,rw,rh);
    ctx.lineWidth = 1;
    ctx.strokeStyle = 'rgba(90,190,180,0.055)';
    ctx.beginPath();
    for (let c = 0; c <= room.cols; c++){ ctx.moveTo(rx+c*CELL*s,ry); ctx.lineTo(rx+c*CELL*s,ry+rh); }
    for (let r2 = 0; r2 <= room.rows; r2++){ ctx.moveTo(rx,ry+r2*CELL*s); ctx.lineTo(rx+rw,ry+r2*CELL*s); }
    ctx.stroke();
    // 每 4 格一条略亮的线，读图更容易
    ctx.strokeStyle = 'rgba(90,190,180,0.10)';
    ctx.beginPath();
    for (let c = 0; c <= room.cols; c += 4){ ctx.moveTo(rx+c*CELL*s,ry); ctx.lineTo(rx+c*CELL*s,ry+rh); }
    for (let r2 = 0; r2 <= room.rows; r2 += 4){ ctx.moveTo(rx,ry+r2*CELL*s); ctx.lineTo(rx+rw,ry+r2*CELL*s); }
    ctx.stroke();
    ctx.strokeStyle = i===activeRoom ? 'rgba(115,242,206,.8)' : 'rgba(115,242,206,.25)';
    ctx.strokeRect(rx,ry,rw,rh);
    ctx.fillStyle = 'rgba(115,242,206,.75)';
    ctx.font = '12px system-ui';
    ctx.fillText(`${i+1}·${room.title||'房间'}  ${room.cols}×${room.rows}格`, rx+6, ry-6);
    if (i < proj.rooms.length-1){
      ctx.fillStyle = 'rgba(255,180,118,.5)';
      ctx.fillText('↓ 井道落差', rx+rw/2-34, ry+rh+14);
    }
  });
  proj.rooms.forEach((room,i) => room.entities.forEach((e,j) =>
    drawEntity(e,i,j, selected && selected.roomIdx===i && selected.index===j)));
  if (drag && drag.mode==='paint' && brush){
    const def = KINDS[brush];
    const cx1 = Math.min(drag.from.cx,drag.cur.cx), cx2 = Math.max(drag.from.cx,drag.cur.cx);
    const cy1 = Math.min(drag.from.cy,drag.cur.cy), cy2 = Math.max(drag.from.cy,drag.cur.cy);
    let cw = cx2-cx1+1, ch = cy2-cy1+1;
    if (def.thin||def.strip) ch = 1;
    if (def.single){ cw=1; ch=1; }
    const [px,py] = w2s(cx1*CELL, cy1*CELL);
    ctx.fillStyle = hexA(def.sw,0.4);
    ctx.fillRect(px,py,cw*CELL*s,ch*CELL*s);
    ctx.strokeStyle = hexA(def.sw,0.9);
    ctx.strokeRect(px,py,cw*CELL*s,ch*CELL*s);
    if (brush === 'arc'){
      const r = Math.max(1, Math.min(cw,ch))*CELL;
      ctx.strokeStyle = 'rgba(226,240,239,.5)';
      ctx.beginPath(); ctx.arc(px,py,r*s,0,Math.PI/2); ctx.stroke();
    }
  }
  if (!playing && cv._hover && brush){
    const loc = locateRow(cv._hover.cy);
    if (loc && loc.room === activeRoom && cv._hover.cx >= 0 && cv._hover.cx < proj.rooms[activeRoom].cols){
      const [px,py] = w2s(cv._hover.cx*CELL, (roomY0(activeRoom)+loc.cy)*CELL);
      ctx.strokeStyle = 'rgba(226,240,239,.35)';
      ctx.strokeRect(px,py,CELL*s,CELL*s);
    }
  }
}

function drawEntity(e, roomIdx, index, isSel, runtime){
  const def = KINDS[e.type];
  const r = entityRect(e, roomIdx);
  const s = view.scale;
  const [px,py] = w2s(r.x,r.y);
  const pw = r.w*s, ph = Math.max(r.h*s,3);
  ctx.save();
  switch (e.type){
    case 'platform': case 'shelf': case 'wall': {
      const kind = Number(e.params.kind ?? def.kind ?? 0);
      ctx.fillStyle = kind===1 ? '#2f4a58' : kind===2 ? '#1b2f3a' : '#263f4d';
      ctx.fillRect(px,py,pw,ph);
      ctx.strokeStyle = '#446475'; ctx.strokeRect(px+0.5,py+0.5,pw-1,ph-1);
      if (kind===1){ ctx.fillStyle = '#7ef2ce'; ctx.fillRect(px+2,py,6,3); ctx.fillRect(px+pw-8,py,6,3); }
      if (kind===2 && pw > 8){ ctx.fillStyle = 'rgba(68,100,117,.5)'; ctx.fillRect(px+pw-4,py+4,2,ph-8); }
      break;
    }
    case 'gate':
      ctx.fillStyle = '#694338'; ctx.fillRect(px,py,pw,ph);
      ctx.strokeStyle = '#ffb476'; ctx.strokeRect(px+0.5,py+0.5,pw-1,ph-1);
      ctx.strokeStyle = '#291e25'; ctx.lineWidth = 2;
      for (const off of [0.25,0.5,0.75]){
        const x = px+pw*off;
        ctx.beginPath(); ctx.moveTo(x,py+2); ctx.lineTo(x-4,py+Math.min(8,ph)); ctx.lineTo(x+2,py+Math.min(13,ph)); ctx.stroke();
      }
      ctx.lineWidth = 1;
      if (pw > 40){ ctx.fillStyle = '#ffb476'; ctx.font = '10px Consolas,monospace'; ctx.fillText(String(e.params.break_energy??250),px+4,py-4); }
      break;
    case 'dock':
      ctx.fillStyle = '#1d4a3d'; ctx.fillRect(px,py,pw,ph);
      ctx.strokeStyle = '#7ef2ce'; ctx.strokeRect(px+0.5,py+0.5,pw-1,ph-1);
      ctx.fillStyle = 'rgba(126,242,206,.85)'; ctx.font = '10px system-ui';
      if (pw > 28) ctx.fillText('回收',px+4,py+ph-4);
      break;
    case 'spawn': {
      ctx.fillStyle = 'rgba(126,242,206,.16)'; ctx.fillRect(px,py,pw,ph);
      ctx.strokeStyle = '#7ef2ce'; ctx.strokeRect(px+0.5,py+0.5,pw-1,ph-1);
      const [fx,fy] = w2s(r.x+r.w/2, r.y - 16);
      ctx.beginPath(); ctx.arc(fx,fy,5,0,7); ctx.fillStyle='#7ef2ce'; ctx.fill();
      ctx.font='10px system-ui'; ctx.fillText('出生',px+2,py+ph-3);
      break;
    }
    case 'arc': drawArc(e, roomIdx); break;
    case 'talk': drawTalk(e, roomIdx, runtime); break;
    case 'pushable':
      drawBlockShape(px,py,pw,ph,e, runtime);
      break;
    default: drawComponent(e,def,px,py,pw,ph,runtime);
  }
  if (isSel){
    ctx.strokeStyle = '#ffffff'; ctx.lineWidth = 1.5;
    ctx.strokeRect(px-2,py-2,pw+4,Math.max(ph+4,CELL*s+2));
    ctx.lineWidth = 1;
  }
  ctx.restore();
}

function drawArc(e, roomIdx){
  const s = view.scale;
  const r = Math.max(1, Math.round(Number(e.params.radius_cells)||4))*CELL;
  const rp = entityRect(e, roomIdx);
  const ox = rp.x, oy = rp.y;
  const P = p => w2s(ox+p.x, oy+p.y);
  const poly = pts => {
    ctx.beginPath();
    pts.forEach((p,i)=>{ const [x,y]=P(p); i?ctx.lineTo(x,y):ctx.moveTo(x,y); });
    ctx.closePath();
  };
  const shape = Number(e.params.shape)|0;
  const pipe = Number(e.params.mode) === 1;
  const fill = pipe ? '#172a37' : '#263f4d';
  ctx.lineJoin = 'round';
  if (shape === 1){
    const arc = [];
    if (pipe){
      for (let i = 0; i <= 48; i++){
        const a = Math.PI*i/48;
        arc.push(v(r+r*Math.cos(a), r*Math.sin(a)));
      }
      poly([v(0,0),v(0,r),v(2*r,r),v(2*r,0),...arc]);
    } else {
      for (let i = 0; i <= 48; i++){
        const a = Math.PI + Math.PI*i/48;
        arc.push(v(r+r*Math.cos(a), r+r*Math.sin(a)));
      }
      poly([...arc,v(r,r)]);
    }
    ctx.fillStyle = fill; ctx.fill();
    ctx.beginPath();
    arc.forEach((p,i)=>{ const [x,y]=P(p); i?ctx.lineTo(x,y):ctx.moveTo(x,y); });
    ctx.strokeStyle = '#446475'; ctx.lineWidth = 2; ctx.stroke();
    ctx.lineWidth = 1;
    if (pipe){
      for (const seg of [[v(0,0),v(0,r)],[v(2*r,0),v(2*r,r)]]){
        const a=P(seg[0]), b=P(seg[1]);
        ctx.beginPath(); ctx.moveTo(a[0],a[1]); ctx.lineTo(b[0],b[1]); ctx.stroke();
      }
    } else {
      const a=P(v(0,r)), b=P(v(2*r,r));
      ctx.beginPath(); ctx.moveTo(a[0],a[1]); ctx.lineTo(b[0],b[1]); ctx.stroke();
    }
    const [lx,ly] = P(v(8, 14));
    ctx.fillStyle = 'rgba(226,240,239,.75)'; ctx.font='10px Consolas,monospace';
    ctx.fillText(`R ${e.params.radius_cells} 格`, lx, ly);
  } else {
    const frame = arcFrame(r, Number(e.params.orientation)|0);
    const corner = frame[0], u1 = frame[1], u2 = frame[2];
    const sweep = Math.sign(u1.x*u2.y-u1.y*u2.x) || 1;
    const arc = [];
    for (let i = 0; i <= 24; i++){
      const dir = vrot(u1, Math.PI/2*sweep*i/24);
      arc.push(vadd(corner, vscale(dir,r)));
    }
    if (pipe){
      poly([...arc, vadd(corner, vadd(vscale(u1,r),vscale(u2,r)))]);
    } else {
      poly([corner, ...arc]);
    }
    ctx.fillStyle = fill; ctx.fill();
    ctx.beginPath();
    arc.forEach((p,i)=>{ const [x,y]=P(p); i?ctx.lineTo(x,y):ctx.moveTo(x,y); });
    ctx.strokeStyle = '#446475'; ctx.lineWidth = 2; ctx.stroke();
    ctx.lineWidth = 1;
    const edges = pipe
      ? [[vadd(corner,vscale(u1,r)), vadd(corner,vadd(vscale(u1,r),vscale(u2,r)))],
         [vadd(corner,vscale(u2,r)), vadd(corner,vadd(vscale(u1,r),vscale(u2,r)))]]
      : [[corner, vadd(corner,vscale(u1,r))],[corner, vadd(corner,vscale(u2,r))]];
    for (const seg of edges){
      const a=P(seg[0]), b=P(seg[1]);
      ctx.beginPath(); ctx.moveTo(a[0],a[1]); ctx.lineTo(b[0],b[1]); ctx.stroke();
    }
    const [lx,ly] = P(vadd(corner, vadd(vscale(u1,8),vscale(u2,16))));
    ctx.fillStyle = 'rgba(226,240,239,.75)'; ctx.font='10px Consolas,monospace';
    ctx.fillText(`R ${e.params.radius_cells}${pipe?' 凹':' 凸'}`, lx, ly);
  }
}

function drawTalk(e, roomIdx, runtime){
  const s = view.scale;
  const r = entityRect(e, roomIdx);
  const [px,py] = w2s(r.x,r.y);
  const pw = r.w*s, ph = Math.max(r.h*s,16);
  const near = !!runtime?.near;
  const hue = near ? '#7ef2ce' : '#446475';
  const bx = px+4, by = py+2, bw = Math.max(10,pw-8), bh = Math.max(10,ph-8);
  ctx.fillStyle = hexA(hue, near?0.26:0.14);
  ctx.fillRect(bx,by,bw,bh);
  ctx.strokeStyle = hue; ctx.lineWidth = near?1.6:1;
  ctx.strokeRect(bx+0.5,by+0.5,bw-1,bh-1);
  ctx.beginPath(); ctx.moveTo(bx+10,by+bh); ctx.lineTo(bx+18,by+bh); ctx.lineTo(bx+12,by+bh+7); ctx.closePath();
  ctx.fillStyle = hexA(hue,0.45); ctx.fill();
  const cx = bx+bw*0.5, cy = by+bh*0.5;
  for (let i=0;i<3;i++){
    ctx.beginPath(); ctx.arc(cx+(i-1)*11,cy-1,2.6,0,7); ctx.fillStyle = hexA(hue,0.9); ctx.fill();
  }
  ctx.fillStyle = hexA(hue,0.95); ctx.font='11px system-ui';
  ctx.fillText(String(e.params.speaker||'旁白'), bx, by-5);
  if (near){ ctx.fillStyle = '#7ef2ce'; ctx.font='bold 12px Consolas,monospace'; ctx.fillText('E', bx+bw-12, by-5); }
  if (e.params.one_shot && runtime?.talked){
    ctx.fillStyle = 'rgba(143,169,179,.6)'; ctx.font='9px system-ui';
    ctx.fillText('已读', bx, by+bh+14);
  }
}

function drawComponent(e, def, px, py, pw, ph, runtime){
  const s = view.scale;
  ctx.fillStyle = hexA(def.sw,0.85); ctx.fillRect(px,py,pw,ph);
  ctx.strokeStyle = hexA(def.sw,1); ctx.strokeRect(px+0.5,py+0.5,pw-1,ph-1);
  ctx.fillStyle = '#e2f0ef'; ctx.font = '10px system-ui';
  if (pw > 36 && ph > 16) ctx.fillText(def.name.slice(0,6), px+3, py+ph-3);
  switch (e.type){
    case 'ice':
      ctx.strokeStyle='rgba(255,255,255,.7)';
      ctx.beginPath(); ctx.moveTo(px+2,py+2); ctx.lineTo(px+pw-2,py+2); ctx.stroke();
      ctx.fillStyle='rgba(143,215,255,.16)'; ctx.fillRect(px,py,pw,ph);
      break;
    case 'conveyor': {
      const dir = Number(e.params.direction??1);
      const flip = runtime?.flipped ? -1 : 1;
      const dx = [-1,1,0,0][dir]*flip, dy=[0,0,-1,1][dir]*flip;
      ctx.fillStyle='#7ef2ce';
      ctx.font='bold 10px Consolas,monospace';
      for (let x = px+8; x < px+pw-6; x += 18){
        const y = py + ph/2;
        ctx.beginPath();
        ctx.moveTo(x-4*dx-3*dy*0, y-3);
        ctx.lineTo(x+4*dx, y+3*dy);
        ctx.lineTo(x-3, y+3);
        ctx.strokeStyle='#7ef2ce'; ctx.stroke();
      }
      break;
    }
    case 'trampoline':
      ctx.fillStyle='#7ef2ce'; ctx.fillRect(px+2,py+2,pw-4,4);
      break;
    case 'one_way':
      ctx.fillStyle='rgba(255,255,255,.55)'; ctx.font='9px system-ui';
      if (pw > 24) ctx.fillText(['↓穿','↑穿','→穿','←穿'][Number(e.params.solid_face??0)], px+3, py+10);
      break;
    case 'breakable':
      if (runtime?.broken){
        ctx.strokeStyle='rgba(255,180,118,.25)'; ctx.setLineDash([4,4]);
        ctx.strokeRect(px+0.5,py+0.5,pw-1,Math.max(ph-1,2)); ctx.setLineDash([]);
      } else {
        if (pw>30){ ctx.fillStyle='#ffb476'; ctx.font='10px Consolas'; ctx.fillText(String(e.params.threshold??320), px+3, py+ph-3); }
        for (let i=0;i<Math.min(runtime?.cracks||0,3);i++){
          const x = px+pw*(0.25+0.22*i);
          ctx.strokeStyle='#291e25'; ctx.beginPath(); ctx.moveTo(x,py+2); ctx.lineTo(x-4,py+8); ctx.lineTo(x+2,py+12); ctx.stroke();
        }
      }
      break;
    case 'impact_plate': {
      const pressed = !!runtime?.triggered;
      ctx.fillStyle = pressed ? '#7ef2ce' : '#365651';
      const inset = Math.min(4,pw*0.12);
      ctx.fillRect(px+inset, py+(pressed?7:3), Math.max(0,pw-2*inset), Math.max(0,ph-10));
      if (pw >= 44){
        ctx.fillStyle = pressed ? '#0d3028' : '#e2f0ef';
        ctx.fillText(pressed ? '通电' : '踩踏', px+inset+3, py+ph*0.66);
      }
      break;
    }
    case 'pushable':
      drawBlockShape(px,py,pw,ph,e,runtime);
      break;
    case 'piston': {
      const ext = runtime?.pistonExtension ?? (playing?0:1);
      // 复用一个只读的临时组件对象算杆的屏幕矩形
      const proto = {type:'piston',e,rect:{x:entityRect(e,activeRoom).x,y:entityRect(e,activeRoom).y,
        w:entityRect(e,activeRoom).w,h:entityRect(e,activeRoom).h},pistonExtension:ext};
      const rod = pistonRodRect(proto);
      const [rx,ry] = w2s(rod.x,rod.y);
      ctx.fillStyle = playing ? '#466774' : 'rgba(94,132,146,.42)';
      ctx.fillRect(rx,ry,rod.w*s,rod.h*s);
      ctx.strokeStyle = ext>0.6 ? '#7ef2ce' : '#6f95a6';
      ctx.strokeRect(rx,ry,rod.w*s,rod.h*s);
      break;
    }
    case 'damping':
      ctx.fillStyle='rgba(143,215,255,.13)';
      for (let i=1;i<4;i++) ctx.fillRect(px,py+ph*i/4,pw,2);
      break;
    case 'goal':
      ctx.fillStyle='#7ef2ce'; ctx.fillRect(px+3,py+2,pw-6,Math.max(2,ph-4));
      if (runtime?.lit){ ctx.strokeStyle='#ffb476'; ctx.strokeRect(px-1,py-1,pw+2,ph+2); }
      break;
    case 'solid_block':
      ctx.fillStyle='#446475'; ctx.font='9px Consolas';
      if (pw>30) ctx.fillText('SOLID', px+3, py+ph-4);
      break;
    case 'membrane':
      ctx.strokeStyle=hexA('#8ff5d6',.5);
      for (let x=px+5;x<px+pw-4;x+=14){ ctx.beginPath(); ctx.moveTo(x,py+2); ctx.lineTo(x,py+ph-2); ctx.stroke(); }
      break;
    case 'sticky':
      ctx.fillStyle='rgba(255,180,118,.5)';
      for (let x=px+4;x<px+pw-4;x+=10){ ctx.beginPath(); ctx.arc(x,py+ph/2,2,0,7); ctx.fill(); }
      break;
  }
  if (e.params.channel){
    ctx.fillStyle = '#7ef2ce'; ctx.font = '9px Consolas';
    ctx.fillText('→'+e.params.channel, px+3, py+10);
  }
}
function drawBlockShape(px,py,pw,ph,e,runtime){
  ctx.fillStyle='#4a3a28'; ctx.fillRect(px,py,pw,ph);
  ctx.strokeStyle='#b08254'; ctx.lineWidth=2; ctx.strokeRect(px+1,py+1,Math.max(2,pw-2),Math.max(2,ph-2));
  ctx.lineWidth=1;
  ctx.strokeStyle='#8a6340';
  ctx.beginPath(); ctx.moveTo(px+4,py+4); ctx.lineTo(px+pw-4,py+ph-4);
  ctx.moveTo(px+pw-4,py+4); ctx.lineTo(px+4,py+ph-4); ctx.stroke();
  if (pw>30){
    ctx.fillStyle='rgba(255,235,200,.8)'; ctx.font='9px Consolas';
    ctx.fillText(String(e.params.mass??1.0), px+4, py+ph-3);
  }
}

/* ============================================================================
   绘制：试玩
   ========================================================================== */
function drawPlay(){
  const w = cv.width/(window.devicePixelRatio||1), h = cv.height/(window.devicePixelRatio||1);
  ctx.clearRect(0,0,w,h);
  ctx.fillStyle = '#080f17'; ctx.fillRect(0,0,w,h);
  const s = view.scale, offs = roomOffsets();
  proj.rooms.forEach((room,i) => {
    const [rx,ry] = w2s(0, offs[i]*CELL);
    const rw = room.cols*CELL*s, rh = room.rows*CELL*s;
    ctx.fillStyle = i===activeRoom ? '#0c1926' : '#0a141d';
    ctx.fillRect(rx,ry,rw,rh);
    ctx.strokeStyle = 'rgba(90,190,180,0.045)'; ctx.lineWidth=1;
    ctx.beginPath();
    for (let c=0;c<=room.cols;c++){ ctx.moveTo(rx+c*CELL*s,ry); ctx.lineTo(rx+c*CELL*s,ry+rh); }
    for (let r2=0;r2<=room.rows;r2++){ ctx.moveTo(rx,ry+r2*CELL*s); ctx.lineTo(rx+rw,ry+r2*CELL*s); }
    ctx.stroke();
    ctx.strokeStyle = i===activeRoom ? 'rgba(115,242,206,.55)' : 'rgba(115,242,206,.18)';
    ctx.strokeRect(rx,ry,rw,rh);
    ctx.fillStyle = 'rgba(115,242,206,.6)'; ctx.font='12px system-ui';
    ctx.fillText(room.title||'', rx+6, ry-6);
  });
  if (!sim) return;
  proj.rooms.forEach((room,i) => room.entities.forEach(e => {
    if (e.type === 'spawn') return;
    if (e.type === 'pushable') return;
    const c = sim.comps.find(cc => cc.e === e);
    if (e.type === 'gate' && sim.gates.find(g=>g.e===e)?.broken) return;
    if (c && c.retired) return;
    drawEntity(e,i,-1,false,c);
  }));
  for (const b of sim.blocks){
    const [x,y] = w2s(b.x,b.y);
    drawBlockShape(x,y,b.w*s,b.h*s,b.e,{});
  }
  drawPlayer();
  drawPlayHud();
}

function drawPlayer(){
  const rig = sim.rig;
  if (!rig) return;
  const t = sim.tuning;
  const s = view.scale;
  const [hx,hy] = w2s(rig.head.pos.x, rig.head.pos.y);
  const [fx,fy] = w2s(rig.foot.pos.x, rig.foot.pos.y);
  const span = vsub(rig.foot.pos,rig.head.pos);
  const len = vlen(span);
  const perp = len > 1e-4 ? v(-span.y/len, span.x/len) : v(1,0);
  const coilHue = sim.springBlocked > 0 ? '#ff7a6b'
    : (rig.releaseGlow > 0 ? '#ffb476' : (rig.charging ? '#ffd0a0' : '#7ef2ce'));
  ctx.strokeStyle = rig.split ? (rig.reeling?'#d9a05b':'#9fb3c8') : coilHue;
  ctx.lineWidth = Math.max(1.5, (rig.split?1.5:3)*s*0.6);
  ctx.beginPath();
  const n = Math.max(4, Math.floor(len/9));
  const amp = rig.split ? 1.5 : 10.5;
  for (let i=0;i<=n;i++){
    const k = i/n;
    const zig = (i===0||i===n) ? 0 : (i%2 ? amp : -amp);
    const x = hx + (fx-hx)*k + perp.x*zig*s*0.8;
    const y = hy + (fy-hy)*k + perp.y*zig*s*0.8;
    i?ctx.lineTo(x,y):ctx.moveTo(x,y);
  }
  ctx.stroke();
  ctx.lineWidth = 1;

  const up = len > 1e-4 ? vnorm(vsub(rig.head.pos, rig.foot.pos)) : v(0,-1);
  const right = v(-up.y, up.x);
  drawBodyCircle(rig.head, hx, hy, s, up, right, false, rig);
  drawBodyCircle(rig.foot, fx, fy, s, up, right, true, rig);

  if (rig.charging){
    const barW = 44, barH = 6;
    const bx = fx-barW/2, by = fy - rig.foot.radius*s - 16;
    ctx.fillStyle = 'rgba(10,17,27,.75)'; ctx.fillRect(bx,by,barW,barH);
    ctx.fillStyle = '#ffb476'; ctx.fillRect(bx+1,by+1,(barW-2)*rig.charge,barH-2);
  }
  if (rig.split && rig.reeling){
    ctx.fillStyle = 'rgba(217,160,91,.9)'; ctx.font='11px system-ui';
    ctx.fillText(`收回中 · ${rig.control===1?'上半身':'下半身'}固定`, 14, cv.height/(window.devicePixelRatio||1)-14);
  }
}
function drawBodyCircle(body, sx, sy, s, up, right, isFoot, rig){
  const r = body.radius*s;
  ctx.beginPath(); ctx.arc(sx,sy,r,0,Math.PI*2);
  ctx.fillStyle = isFoot ? '#adcac7' : '#d9f7ed';
  ctx.fill();
  ctx.strokeStyle = '#263e4a'; ctx.lineWidth = 2; ctx.stroke();
  // 与轴线垂直的“关节带”
  ctx.save();
  ctx.translate(sx,sy);
  ctx.rotate(Math.atan2(up.y,up.x)+Math.PI/2);
  ctx.strokeStyle = '#263e4a'; ctx.lineWidth = Math.max(2, r*0.16);
  ctx.beginPath();
  ctx.moveTo(-r*0.8, isFoot ? r*0.55 : -r*0.55);
  ctx.lineTo(r*0.8, isFoot ? r*0.55 : -r*0.55);
  ctx.stroke();
  ctx.restore();
  if (!isFoot){
    // 眼睛朝面向的一侧
    const ex = right.x*rig.facing*0.35*r, ey = right.y*rig.facing*0.35*r;
    const ux = up.x*0.15*r, uy = up.y*0.15*r;
    ctx.fillStyle='#263e4a';
    ctx.beginPath(); ctx.arc(sx+ex+ux+right.x*0.22*r, sy+ey+uy+right.y*0.22*r, Math.max(1.5,r*0.11),0,7); ctx.fill();
    ctx.beginPath(); ctx.arc(sx+ex+ux-right.x*0.22*r, sy+ey+uy-right.y*0.22*r, Math.max(1.5,r*0.11),0,7); ctx.fill();
  }
  if (isStuck(body)){
    ctx.strokeStyle='#ffb476'; ctx.lineWidth=2;
    ctx.beginPath(); ctx.arc(sx,sy,r+4,0,7); ctx.stroke();
  }
  if (rig.split && ((rig.control===1) === !isFoot)){
    ctx.strokeStyle='#7ef2ce'; ctx.lineWidth=1.5; ctx.setLineDash([4,3]);
    ctx.beginPath(); ctx.arc(sx,sy,r+8,0,7); ctx.stroke(); ctx.setLineDash([]);
  }
  if (rig.rod){
    ctx.strokeStyle='rgba(255,180,118,.35)'; ctx.lineWidth=1;
    ctx.beginPath(); ctx.arc(sx,sy,r+2,0,7); ctx.stroke();
  }
}

function wrapCanvasText(text, maxWidth, maxLines){
  const lines = [];
  let line = '';
  for (const ch of String(text)){
    const test = line + ch;
    if (ctx.measureText(test).width > maxWidth && line){
      lines.push(line);
      line = ch;
      if (lines.length >= maxLines){ lines[maxLines-1] = lines[maxLines-1].slice(0,-1) + '…'; return lines; }
    } else line = test;
  }
  if (line) lines.push(line);
  return lines.slice(0,maxLines);
}

function drawPlayHud(){
  const w = cv.width/(window.devicePixelRatio||1);
  const h = cv.height/(window.devicePixelRatio||1);
  if (sim.completed){
    ctx.fillStyle='rgba(6,20,16,.78)'; ctx.fillRect(w/2-150,h/2-34,300,68);
    ctx.strokeStyle='#7ef2ce'; ctx.strokeRect(w/2-150,h/2-34,300,68);
    ctx.fillStyle='#7ef2ce'; ctx.font='bold 18px system-ui'; ctx.textAlign='center';
    ctx.fillText('已抵达回收站', w/2, h/2+2);
    ctx.font='11px system-ui'; ctx.fillStyle='#8fa9b3';
    ctx.fillText('R 重生 · Esc 返回编辑', w/2, h/2+24);
    ctx.textAlign='left';
  }
  if (sim.talkTarget && !sim.dialogOpen){
    const c = sim.talkTarget;
    const [tx,ty] = w2s(c.rect.x+c.rect.w/2, c.rect.y);
    const text = `E  和「${c.e.params.speaker||'旁白'}」对话`;
    ctx.font='12px system-ui';
    const tw = ctx.measureText(text).width+18;
    ctx.fillStyle='rgba(6,20,16,.82)'; ctx.fillRect(tx-tw/2, ty-38, tw, 24);
    ctx.strokeStyle='#7ef2ce'; ctx.strokeRect(tx-tw/2, ty-38, tw, 24);
    ctx.fillStyle='#7ef2ce'; ctx.textAlign='center'; ctx.fillText(text, tx, ty-21); ctx.textAlign='left';
  }
  if (sim.dialogOpen){
    const bw = Math.min(680, w-40), bh = 96;
    const bx = (w-bw)/2, by = h-bh-18;
    ctx.fillStyle='rgba(6,20,16,.92)'; ctx.fillRect(bx,by,bw,bh);
    ctx.strokeStyle='#7ef2ce'; ctx.lineWidth=1.5; ctx.strokeRect(bx+0.5,by+0.5,bw-1,bh-1); ctx.lineWidth=1;
    ctx.fillStyle='#7ef2ce'; ctx.font='bold 13px system-ui';
    ctx.fillText(sim.dialogSpeaker||'旁白', bx+16, by+22);
    ctx.fillStyle='#e2f0ef'; ctx.font='13px system-ui';
    const wrapped = wrapCanvasText(sim.dialogLines[sim.dialogIndex] || '', bw-32, 3);
    wrapped.forEach((line,i)=>ctx.fillText(line, bx+16, by+48+i*17));
    ctx.fillStyle='#8fa9b3'; ctx.font='11px system-ui';
    const last = sim.dialogIndex+1 >= sim.dialogLines.length;
    ctx.fillText(`E ${last?'收起':'继续'}  ·  ${sim.dialogIndex+1}/${sim.dialogLines.length}`, bx+16, by+bh-14);
  }
}

/* ============================================================================
   试玩循环
   ========================================================================== */
function startPlay(){
  editedRoom = activeRoom;
  playing = true; drag = null;
  for (const k in KEYS) KEYS[k] = false;
  document.body.classList.add('playing');
  document.getElementById('btnPlay').textContent = '■ 返回编辑 · Esc';
  document.getElementById('btnPlay').classList.remove('primary');
  document.getElementById('playbar').classList.add('on');
  for (const id of ['btnTemplate','btnLoad','btnExportTscn']) document.getElementById(id).disabled = true;
  sim = new Sim();
  sim.build();
  sim.startAt(activeRoom);
  renderRoomBar(); renderInspector(); setCursor(); fitView();
  cv.focus();
  lastTime = performance.now(); acc = 0; teleAt = 0;
  const loop = now => {
    if (!playing) return;
    let dt = Math.min((now-lastTime)/1000, 0.05);
    lastTime = now;
    if (sim.dialogOpen){ acc = 0; }
    else {
      acc += dt;
      let steps = 0;
      while (acc >= PHYSICS_STEP && steps < 40){
        sim.step(PHYSICS_STEP, KEYS);
        acc -= PHYSICS_STEP; steps++;
      }
      const ri = sim.roomAt(sim.rig.foot.pos.x, sim.rig.foot.pos.y);
      if (ri >= 0 && ri !== activeRoom){
        activeRoom = ri; sim.activeRoom = ri;
        renderRoomBar(); renderInspector(); fitView();
      }
      const offs = roomOffsets();
      const bottom = (offs[offs.length-1] + proj.rooms[proj.rooms.length-1].rows + 10)*CELL;
      if (sim.rig.foot.pos.y > bottom || sim.rig.head.pos.y > bottom) sim.respawn(false);
    }
    // 遥测每 ~120 ms 刷一次，避免每帧重建 DOM 拖慢画布。
    if (now - teleAt > 120){
      teleAt = now;
      const state = document.getElementById('playState');
      if (state) state.innerHTML = playStateHtml();
      updateTele();
    }
    drawPlay();
    rafId = requestAnimationFrame(loop);
  };
  rafId = requestAnimationFrame(loop);
}
function stopPlay(){
  playing = false;
  activeRoom = editedRoom;
  cancelAnimationFrame(rafId);
  document.body.classList.remove('playing');
  for (const id of ['btnTemplate','btnLoad','btnExportTscn']) document.getElementById(id).disabled = false;
  document.getElementById('btnPlay').textContent = '▶ 试玩当前房间';
  document.getElementById('btnPlay').classList.add('primary');
  document.getElementById('playbar').classList.remove('on');
  sim = null;
  renderRoomBar(); renderInspector(); setCursor(); fitView();
}
document.getElementById('btnPlay').addEventListener('click', ()=>{ playing ? stopPlay() : startPlay(); });

function playStateHtml(){
  if (!sim || !sim.rig) return '';
  const rig = sim.rig;
  const span = Math.round(vdist(rig.foot.pos, rig.head.pos));
  let mode = rig.split ? `分离 · 控制${rig.control===1?'上半身':'下半身'}` : (rig.rod ? '收缩杆' : (rig.charging ? '蓄力' : (rig.tucked ? '收腿' : '弹簧')));
  return `弹簧 <b>${span}px</b> · ${mode}<br>蓄力 ${Math.round(rig.charge*100)}% · 闸门 ${sim.broken}/${sim.gates.length}`;
}
function updateTele(){
  if (!sim || !sim.rig) return;
  const rig = sim.rig;
  const goalsLit = sim.comps.filter(c=>c.type==='goal'&&c.lit).length;
  const goalsAll = sim.comps.filter(c=>c.type==='goal').length;
  const span = Math.round(vdist(rig.foot.pos, rig.head.pos));
  const tele = document.getElementById('tele');
  if (!tele) return;
  tele.innerHTML = `房间 <b>${activeRoom+1}</b>·${escapeHtml(proj.rooms[activeRoom].title||'')}
    &nbsp;闸门 <b>${sim.broken}/${sim.gates.length}</b>
    ${goalsAll?`&nbsp;目标 <b>${goalsLit}/${goalsAll}</b>`:''}
    &nbsp;弹簧 <b>${span}px</b>
    &nbsp;脚速 <b>${Math.abs(rig.foot.vel.y).toFixed(0)}</b>
    ${rig.split?`&nbsp;分体·<b>${rig.control===1?'上':'下'}</b>`:''}
    ${rig.rod?'&nbsp;<b>收缩杆</b>':''}
    ${sim.completed?'&nbsp;✅':''}`;
}

/* ── 键盘 ── */
window.addEventListener('keydown', e => {
  const modal = document.getElementById('modal');
  if (e.code === 'Escape' && modal.classList.contains('on')){ modal.classList.remove('on'); return; }
  if (e.code === 'Escape' && playing){ stopPlay(); return; }
  if (modal.classList.contains('on')) return;
  if (e.target.closest?.('input, textarea, select, [contenteditable]')) return;
  if (playing){
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    const gameKeys = ['KeyA','KeyD','KeyS','KeyC','ArrowLeft','ArrowRight','ArrowDown','Space','KeyF','KeyE','KeyR'];
    if (gameKeys.includes(e.code)){
      e.preventDefault();
      if (e.repeat) return;
      // 对话打开时物理冻结，只接受 E（和 Esc）；与 game.gd 的 _input 一致。
      if (sim.dialogOpen && e.code !== 'KeyE') return;
      if (e.code === 'KeyR'){ sim.respawn(e.shiftKey); return; }
      if (e.code === 'KeyF'){ sim.fKeyDown(); return; }
      if (e.code === 'Space'){ sim.smallJump(); return; }
      if (e.code === 'KeyE'){
        if (sim.dialogOpen) sim.advanceDialog();
        else if (sim.talkTarget){
          for (const k in KEYS) KEYS[k] = false;
          sim.openDialog(sim.talkTarget);
        }
        return;
      }
      KEYS[e.code] = true;
    }
    return;
  }
  if ((e.code === 'Delete' || e.code === 'Backspace') && selected){ e.preventDefault(); deleteSelected(); }
  else if ((e.ctrlKey || e.metaKey) && e.code === 'KeyD' && selected){ e.preventDefault(); duplicateSelected(); }
});
window.addEventListener('keyup', e => {
  KEYS[e.code] = false;
  if (playing && e.code === 'KeyF' && sim) sim.fKeyUp();
});
window.addEventListener('blur', () => {
  for (const k in KEYS) KEYS[k] = false;
  if (playing && sim && sim.fDown) sim.fKeyUp();
});

/* ============================================================================
   派生指标 / 参数预览
   ========================================================================== */
function measureJump(tuning){
  const pilot = new Sim(tuning);
  pilot.terrain = [{rect:{x:-2000,y:0,w:4000,h:1200},gate:-1,dock:false}];
  pilot.comps = []; pilot.blocks = []; pilot.gates = []; pilot.spawns = []; pilot.goals = [];
  pilot.place(0, -pilot.tuning.footRadius);
  for (let i=0;i<240;i++) pilot.step(PHYSICS_STEP, {});
  const t = pilot.tuning;
  const standing = vdist(pilot.rig.head.pos, pilot.rig.foot.pos) + t.headRadius + t.footRadius;
  const restSpan = vdist(pilot.rig.head.pos, pilot.rig.foot.pos);
  const startBottom = pilot.rig.foot.pos.y + pilot.rig.foot.radius;
  let charged = 0;
  for (let i=0;i<1920 && (i<120 || pilot.rig.charge < 1);i++){
    pilot.step(PHYSICS_STEP, {KeyS:true});
    charged = pilot.rig.charge;
  }
  let peak = startBottom;
  for (let i=0;i<960;i++){
    pilot.step(PHYSICS_STEP, {});
    peak = Math.min(peak, pilot.rig.foot.pos.y + pilot.rig.foot.radius);
  }
  return {height:startBottom-peak, charge:charged, standing, restSpan};
}
function updateMetrics(){
  const m = measureJump(proj.tuning);
  const d = deriveTuning(proj.tuning);
  const jumpEl = document.getElementById('jumpMessage');
  if (jumpEl) jumpEl.textContent = `实测满蓄跳高 ${Math.round(m.height)} px（标定 ${proj.tuning.jumpHeight.toFixed(1)} px）· 杆长 ${d.rodSettle.toFixed(1)} px`;
  const metrics = document.getElementById('metrics');
  if (!metrics) return;
  const cells = px => `${(px/CELL).toFixed(2)} 格`;
  const energyPer4 = FIXED.footMass*proj.tuning.gravity*(4*CELL)/GRAV_ENERGY;
  metrics.innerHTML = `
    <div class="metric"><span>站立总高</span><b>${m.standing.toFixed(1)} px<span class="mcells">${cells(m.standing)}</span></b></div>
    <div class="metric"><span>静止弹簧间距</span><b>${m.restSpan.toFixed(1)} px</b></div>
    <div class="metric"><span>压缩下限 / 拉伸上限</span><b>${d.minLength.toFixed(0)} / ${d.maxLength.toFixed(0)} px</b></div>
    <div class="metric"><span>正常跳 / 小跳</span><b>${m.height.toFixed(0)} / ${(proj.tuning.jumpHeight/2).toFixed(0)} px</b></div>
    <div class="metric"><span>小跳初速</span><b>${d.smallJumpSpeed.toFixed(0)} px/s</b></div>
    <div class="metric"><span>下落 4 格能量</span><b>${energyPer4.toFixed(0)}</b></div>
    ${[250,320,650,925].map(v2=>`<div class="metric"><span>门槛 ${v2}</span><b>${(v2/energyPer4).toFixed(1)} 格</b></div>`).join('')}`;
  drawShapePreview();
}
function drawShapePreview(){
  const canvas = document.getElementById('shapePreview');
  if (!canvas) return;
  const g = canvas.getContext('2d');
  const {width,height} = canvas;
  const t = proj.tuning;
  const d = deriveTuning(t);
  g.clearRect(0,0,width,height);
  g.fillStyle = '#111e2a'; g.fillRect(0,0,width,height);
  const floor = height-16;
  const span = d.standSpan;
  const scale = Math.min((height-34)/(span+t.headRadius+t.footRadius+t.restLength*0.25), 1.35);
  const x = width*0.36;
  const footY = floor - t.footRadius*scale;
  const headY = footY - span*scale;
  g.strokeStyle = '#2c4658'; g.lineWidth = 1;
  g.beginPath(); g.moveTo(14,floor); g.lineTo(width-14,floor); g.stroke();
  for (let y = floor-CELL*scale*2; y > 8; y -= CELL*scale*2){
    g.beginPath(); g.moveTo(14,y); g.lineTo(width-14,y); g.stroke();
  }
  g.strokeStyle = '#dcecef'; g.lineWidth = 2.5;
  g.beginPath();
  g.moveTo(x,headY);
  const n = 12;
  for (let i=1;i<n;i++) g.lineTo(x+(i%2?-8:8), headY+(footY-headY)*i/n);
  g.lineTo(x,footY); g.stroke();
  g.beginPath(); g.arc(x,headY,t.headRadius*scale,0,7); g.fillStyle='#d9f7ed'; g.fill();
  g.strokeStyle='#263e4a'; g.lineWidth=2; g.stroke();
  g.beginPath(); g.arc(x,footY,t.footRadius*scale,0,7); g.fillStyle='#adcac7'; g.fill(); g.stroke();
  g.fillStyle='#e2f0ef'; g.font='12px system-ui';
  g.fillText(`头 r=${t.headRadius}`, width*0.62, headY+5);
  g.fillStyle='#adcac7';
  g.fillText(`脚 r=${t.footRadius}`, width*0.62, footY+5);
  g.fillStyle='#8fa9b3'; g.font='11px system-ui';
  g.fillText(`中心距 ${span.toFixed(0)} px · 弹簧 ${d.restLength.toFixed(0)} px`, width*0.55, height-14);
}

/* ============================================================================
   导出
   ========================================================================== */
function download(name, text, mime='text/plain'){
  const blob = new Blob([text], {type:mime});
  const a = document.createElement('a');
  a.href = URL.createObjectURL(blob);
  a.download = name;
  a.click();
  setTimeout(()=>URL.revokeObjectURL(a.href), 4000);
}
function levelName(){
  const r = proj.rooms[0];
  return (r && r.title ? r.title : '关卡').replace(/[^\w\u4e00-\u9fa5-]/g,'') || '关卡';
}
function fmtNum(n){ return Number.isFinite(Number(n)) ? String(Number(n)) : '0'; }
function q(s){ return JSON.stringify(String(s)); }

function buildTscn(){
  const C = CELL;
  const offs = roomOffsets();
  const exts = [];
  function ext(type,path){
    const found = exts.find(e=>e.path===path);
    if (found) return found.id;
    const id = String(exts.length+1);
    exts.push({type,path,id});
    return id;
  }
  const GAME = ext('Script','res://game/game.gd');
  const LEVEL = ext('Script','res://level/level.gd');
  const ROOM = ext('Script','res://level/room.gd');
  const platform = ext('PackedScene','res://level/platform.tscn');
  const SCENE = {
    platform, shelf:platform, wall:platform,
    gate:ext('PackedScene','res://level/gate.tscn'),
    dock:ext('PackedScene','res://level/dock.tscn'),
    spawn:ext('PackedScene','res://level/spawn_point.tscn'),
  };
  for (const [id,def] of Object.entries(KINDS)){
    if (def.scene) SCENE[id] = ext('PackedScene','res://'+def.scene);
  }

  let nodes = '';
  const usedNames = new Set();
  function uname(base){
    let n = base, i = 1;
    while (usedNames.has(n)){ i++; n = base+i; }
    usedNames.add(n);
    return n;
  }
  function nodeLine(name, parent, sceneId){
    return `[node name="${name}" parent="${parent}" instance=ExtResource("${sceneId}")]\n`;
  }

  proj.rooms.forEach((room,ri) => {
    const roomName = uname('Room'+String(ri+1).padStart(2,'0'));
    const spawn = room.entities.find(e=>e.type==='spawn');
    const spawnCell = spawn ? {x:spawn.cx,y:spawn.cy} : {x:3,y:room.rows-1};
    nodes += `\n[node name="${roomName}" type="Node2D" parent="Level"]\n`;
    nodes += `script = ExtResource("${ROOM}")\n`;
    nodes += `room_cells = Rect2i(0, 0, ${room.cols}, ${room.rows})\n`;
    nodes += `checkpoint_cell = Vector2i(${spawnCell.x}, ${spawnCell.y})\n`;
    if (offs[ri]) nodes += `position = Vector2(0, ${offs[ri]*C})\n`;
    nodes += `title = ${q(room.title||'')}\n`;
    if (room.hint) nodes += `hint = ${q(room.hint)}\n`;
    if (Number(room.cameraMode) !== 1){
      nodes += `inherit_camera = false\n`;
      nodes += `camera_mode = ${Number(room.cameraMode)||0}\n`;
    }
    nodes += '\n';
    const counters = {};
    for (const e of room.entities){
      const def = KINDS[e.type];
      const sceneId = SCENE[e.type];
      const prefix = TYPE_PREFIX[e.type] || 'Node';
      counters[prefix] = (counters[prefix]||0)+1;
      const nodeName = uname(prefix+counters[prefix]);
      const px = e.cx*C, py = e.cy*C;
      nodes += nodeLine(nodeName, `Level/${roomName}`, sceneId);
      if (px || py) nodes += `position = Vector2(${px}, ${py})\n`;
      if (e.type === 'spawn'){
        nodes += '\n';
        continue;
      }
      if (def.kind !== undefined) nodes += `kind = ${Number(e.params.kind ?? def.kind)}\n`;
      if (!def.single && e.type !== 'arc') nodes += `cells = Vector2i(${e.cw}, ${e.ch})\n`;
      if (def.scene && e.params.active === false) nodes += `active = false\n`;
      if (['breakable','impact_plate','conveyor','piston'].includes(e.type) && e.params.channel)
        nodes += `channel = ${q(e.params.channel)}\n`;
      if (e.type === 'arc'){
        nodes += `shape = ${Number(e.params.shape)||0}\n`;
        nodes += `orientation = ${Number(e.params.orientation)||0}\n`;
        nodes += `mode = ${Number(e.params.mode)||0}\n`;
        nodes += `radius_cells = ${Math.max(1,Math.round(Number(e.params.radius_cells)||4))}\n`;
        nodes += `cells = Vector2i(${e.cw}, ${e.ch})\n`;
      } else {
        for (const pd of def.params || []){
          if (pd.k === 'shape' || pd.k === 'orientation' || pd.k === 'mode' || pd.k === 'radius_cells') continue;
          const value = e.params[pd.k] !== undefined ? e.params[pd.k] : pd.def;
          if (pd.type === 'bool') nodes += `${pd.k} = ${value ? 'true' : 'false'}\n`;
          else if (pd.type === 'text' || pd.type === 'textarea' || pd.type === 'enum')
            nodes += `${pd.k} = ${pd.type==='text'||pd.type==='textarea' ? q(value) : Number(value)}\n`;
          else nodes += `${pd.k} = ${fmtNum(value)}\n`;
        }
      }
      nodes += '\n';
    }
  });

  let out = `[gd_scene load_steps=${exts.length+1} format=3]\n\n`;
  for (const e of exts) out += `[ext_resource type="${e.type}" path="${e.path}" id="${e.id}"]\n`;
  out += `\n[node name="Coilfall" type="Node2D"]\nscript = ExtResource("${GAME}")\nfinish_on_dock_contact = true\n`;
  out += `\n[node name="Level" type="Node2D" parent="."]\nscript = ExtResource("${LEVEL}")\n`;
  out += nodes;
  return out;
}

function showHelp(title, html){
  const box = document.getElementById('modalBox');
  box.innerHTML = `<h3>${title}</h3><pre>${html}</pre><div class="row"><button id="modalOk">知道了</button></div>`;
  document.getElementById('modal').classList.add('on');
  box.querySelector('#modalOk').addEventListener('click',()=>document.getElementById('modal').classList.remove('on'));
}
document.getElementById('modal').addEventListener('click', e => {
  if (e.target.id === 'modal') e.target.classList.remove('on');
});

function exportTscn(){
  const text = buildTscn();
  download(`${levelName()}.tscn`, text);
  const box = document.getElementById('modalBox');
  box.innerHTML = `<h3>导出完成</h3><pre>已下载 <b>${escapeHtml(levelName())}.tscn</b> —— 一个可以直接运行的完整 Godot 场景：

1. 把文件放进项目的 <b>level/</b> 目录（或任意位置）
2. 在 Godot 里双击打开它，按 <b>F6</b> 立即试玩
3. 要设成主场景：项目设置 → 运行 → 主场景

场景结构 = Coilfall(game.gd) → Level(level.gd) → Room(room.gd) → 平台/闸门/组件场景实例。
网格按项目常量 <b>16 px</b> 写出；房间按竖井顺序向下排布。
参数（破板能量、通道、圆弧半径、对话文本…）都写成节点属性覆盖，进 Godot 后可在检查器里继续微调。</pre>
  <div class="row"><button id="modalOk">知道了</button><button id="modalCopy">复制 .tscn 文本</button></div>`;
  document.getElementById('modal').classList.add('on');
  document.getElementById('modalOk').addEventListener('click',()=>document.getElementById('modal').classList.remove('on'));
  document.getElementById('modalCopy').addEventListener('click', async ()=>{
    try { await navigator.clipboard.writeText(text); flash('已复制到剪贴板'); }
    catch { flash('浏览器不允许剪贴板，请用下载的文件'); }
  });
}
function saveJson(){
  download(`${levelName()}.设计稿.json`, JSON.stringify(proj,null,2), 'application/json');
}
function loadJson(){
  const inp = document.createElement('input');
  inp.type='file'; inp.accept='.json,application/json';
  inp.onchange = () => {
    const f = inp.files[0];
    if (!f) return;
    f.text().then(txt => {
      try {
        if (playing) stopPlay();
        proj = readProject(JSON.parse(txt));
        activeRoom = 0; selected = null; brush = null;
        autosave(); renderAll(); fitView();
        flash('读档完成');
      } catch (err){ flash('读档失败：'+err.message); }
    });
  };
  inp.click();
}
document.getElementById('btnExportTscn').addEventListener('click', exportTscn);
document.getElementById('btnSave').addEventListener('click', saveJson);
document.getElementById('btnLoad').addEventListener('click', loadJson);
document.getElementById('btnHelp').addEventListener('click', ()=>showHelp('怎么用这个工具', `
<b>① 拼关卡</b>（左栏「积木」）
　16 px 网格。选一个积木 → 在画布上拖拽摆放（拖多远就多大）。
　圆弧轨道：拖出的框决定半径；之后在检查器改形状/凹凸/半径。
　对话点：拖出气泡区域，检查器里写说话人和多行对话。
　右键删除；选中后拖动 = 移动；Del 删除；Ctrl+D 复制。
　顶部房间条可以加房间（竖井往下叠）、复制、删除。

<b>② 试玩</b>（顶栏 ▶）
　网页试玩是 rig/coil_rig.gd + collision/*.gd 的 240 Hz 移植：
　<span class="key">A</span><span class="key">D</span> 移动　<span class="key">S</span> 蓄力松开发射　
　<span class="key">C</span> 收杆　<span class="key">Space</span> 小跳　
　<span class="key">F</span> 分离（短按切控制 / 长按收回）　<span class="key">E</span> 对话　
　<span class="key">R</span> 重生　<span class="key">Shift+R</span> 整关重置
　砸穿所有闸门 → 落到回收站 = 通关。

<b>③ 调参</b>（左栏「参数」）
　改的是<b>网页预览</b>的手感，方便试数值；导出的场景不带这些数值。
　游戏里对应的真正来源写在每个参数的悬停提示里
　（player/player.tscn 与 rig/coil_rig.gd）。改网格宽度不在选项里：
　项目所有脚本都把 CELL 硬编码成 16 px。

<b>④ 导出</b>
　<b style="color:var(--mint)">导出 Godot 关卡 (.tscn)</b>：一个能直接 F6 运行的场景文件，
　放进 level/ 目录即可；参数全部保留，可以继续在 Godot 检查器里调。

数据会自动保存在浏览器里（localStorage），也可以「存档 JSON / 读档 JSON」分享给队友。`));

/* ============================================================================
   模板
   ========================================================================== */
const TEMPLATES = {
  '井道（一房）': () => {
    const r = newRoom('新井道', false);
    const g = Math.floor(r.cols/2)-2;
    r.entities.push(
      {type:'platform', cx:0, cy:r.rows-1, cw:g, ch:1, params:{kind:0}},
      {type:'gate', cx:g, cy:r.rows-1, cw:4, ch:1, params:{break_energy:250,title:'闸门',hint:'蓄力砸穿，掉下去'}},
      {type:'platform', cx:g+4, cy:r.rows-1, cw:r.cols-g-4, ch:1, params:{kind:0}},
      {type:'spawn', cx:3, cy:r.rows-1, cw:1, ch:1, params:{}},
      {type:'dock', cx:r.cols-5, cy:r.rows-1, cw:3, ch:1, params:{}},
    );
    return [r];
  },
  '组件演示间': () => {
    const r = newRoom('组件演示', false);
    r.cols = 72; r.rows = 40;
    const floor = 39;
    r.entities.push(
      {type:'platform', cx:0, cy:floor, cw:72, ch:1, params:{kind:0}},
      {type:'spawn', cx:2, cy:floor, cw:1, ch:1, params:{}},
      {type:'ice', cx:6, cy:floor, cw:4, ch:1, params:{}},
      {type:'conveyor', cx:11, cy:floor, cw:4, ch:1, params:{}},
      {type:'trampoline', cx:17, cy:floor, cw:2, ch:1, params:{}},
      {type:'impact_plate', cx:21, cy:floor, cw:2, ch:1, params:{trigger_mode:1, channel:'a'}},
      {type:'piston', cx:25, cy:37, cw:2, ch:2, params:{axis:1, channel:'a', mode:2}},
      {type:'breakable', cx:30, cy:floor, cw:2, ch:1, params:{}},
      {type:'sticky', cx:0, cy:34, cw:3, ch:1, params:{}},
      {type:'membrane', cx:34, cy:35, cw:1, ch:4, params:{}},
      {type:'solid_block', cx:36, cy:37, cw:2, ch:2, params:{}},
      {type:'one_way', cx:39, cy:35, cw:3, ch:1, params:{}},
      {type:'damping', cx:44, cy:35, cw:4, ch:4, params:{}},
      {type:'pushable', cx:50, cy:38, cw:1, ch:1, params:{}},
      {type:'goal', cx:53, cy:floor, cw:2, ch:1, params:{}},
      {type:'arc', cx:57, cy:35, cw:4, ch:4, params:{shape:0, orientation:0, mode:0, radius_cells:4}},
      {type:'arc', cx:63, cy:35, cw:6, ch:3, params:{shape:1, orientation:0, mode:1, radius_cells:3}},
      {type:'talk', cx:8, cy:36, cw:4, ch:2, params:{speaker:'向导', text:'这是组件试验场。\n每个积木都对应 components/ 下的一个场景。\n按 E 继续。', radius_cells:4}},
    );
    return [r];
  },
  '圆弧轨道（Arc_Room）': () => {
    // 直接按 level/rooms/Arc_Room.tscn 的摆位转录：这是项目里实测过的布局。
    const r = newRoom('圆弧轨道', false);
    r.cols = 80; r.rows = 32; r.cameraMode = 0;
    r.hint = '从左到右：小滑道起跳、大滑道冲高、登上平台顺凸坡滑下、滑道末端向左折返。倒挂与横躺都是自然物理，R 回到出生点。';
    r.entities.push(
      {type:'platform', cx:0,  cy:28, cw:80, ch:4, params:{kind:0}},
      {type:'wall',     cx:0,  cy:0,  cw:4,  ch:28, params:{kind:2}},
      {type:'wall',     cx:76, cy:0,  cw:4,  ch:28, params:{kind:2}},
      {type:'spawn',    cx:4,  cy:28, cw:1,  ch:1, params:{}},
      {type:'arc',      cx:8,  cy:24, cw:8,  ch:8, params:{shape:0, orientation:0, mode:1, radius_cells:8}},
      {type:'arc',      cx:20, cy:12, cw:16, ch:16, params:{shape:0, orientation:0, mode:1, radius_cells:16}},
      {type:'platform', cx:36, cy:24, cw:4,  ch:4, params:{kind:0}},
      {type:'platform', cx:40, cy:20, cw:8,  ch:4, params:{kind:0}},
      {type:'arc',      cx:48, cy:20, cw:8,  ch:8, params:{shape:0, orientation:2, mode:0, radius_cells:8}},
      {type:'arc',      cx:60, cy:16, cw:12, ch:12, params:{shape:0, orientation:1, mode:0, radius_cells:12}},
      {type:'dock',     cx:68, cy:28, cw:8,  ch:4, params:{}},
      {type:'arc',      cx:16, cy:22, cw:12, ch:6, params:{shape:1, orientation:0, mode:1, radius_cells:6}},
      {type:'talk',     cx:4,  cy:26, cw:4, ch:2, params:{speaker:'弧面守则', text:'凹面把横向速度转成向上。\n凸面让你顺着圆角滑下去，不会磕角。\n倒挂也是自然物理，不是 bug。', radius_cells:4}},
    );
    return [r];
  },
  '对话与分体': () => {
    const r = newRoom('对话与分体', false);
    r.cols = 48; r.rows = 24;
    r.entities.push(
      {type:'platform', cx:0, cy:23, cw:21, ch:1, params:{kind:0}},
      {type:'platform', cx:27, cy:23, cw:21, ch:1, params:{kind:0}},
      {type:'spawn', cx:3, cy:23, cw:1, ch:1, params:{}},
      {type:'talk', cx:8, cy:19, cw:4, ch:2, params:{speaker:'老技师', text:'中间是断口。\n按 F 分离，短按再按一次切换控制上半身。\n长按 F 把另一半收回来。', radius_cells:4}},
      {type:'sticky', cx:20, cy:16, cw:3, ch:1, params:{}},
      {type:'one_way', cx:25, cy:17, cw:4, ch:1, params:{}},
      {type:'goal', cx:34, cy:23, cw:2, ch:1, params:{}},
      {type:'dock', cx:44, cy:23, cw:3, ch:1, params:{}},
    );
    return [r];
  },
  '空房间': () => {
    const r = newRoom('空房间', true);
    r.entities.pop();
    return [r];
  },
};
document.getElementById('btnTemplate').addEventListener('click', () => {
  const box = document.getElementById('modalBox');
  box.innerHTML = `<h3>选一个模板</h3>` +
    Object.keys(TEMPLATES).map(k=>`<button data-tpl="${k}" style="display:block;width:100%;margin-bottom:6px;padding:9px">${k}</button>`).join('') +
    `<div class="row"><button id="modalCancel">取消</button></div>`;
  document.getElementById('modal').classList.add('on');
  box.querySelector('#modalCancel').addEventListener('click',()=>document.getElementById('modal').classList.remove('on'));
  box.querySelectorAll('[data-tpl]').forEach(b=>b.addEventListener('click', ()=>{
    const rooms = TEMPLATES[b.dataset.tpl]();
    proj.rooms.push(...rooms);
    activeRoom = proj.rooms.length-rooms.length;
    selected = null;
    document.getElementById('modal').classList.remove('on');
    autosave(); renderRoomBar(); renderInspector(); fitView();
  }));
});

/* ============================================================================
   自检（浏览器控制台 / Playwright 用）
   ========================================================================== */
window.editorSelfTest = function(){
  const jump = measureJump(proj.tuning);
  const arcProbe = {type:'arc', rect:{x:0,y:0,w:64,h:64},
    e:{params:{shape:0,orientation:0,mode:0,radius_cells:4}}};
  const arcHit = arcDeepestContact(arcProbe, v(10,10), 13, 0);
  const arcMiss = arcDeepestContact(arcProbe, v(100,100), 13, 0);
  const pilot = new Sim();
  pilot.build();
  pilot.startAt(0);
  for (let i=0;i<240;i++) pilot.step(PHYSICS_STEP, {});
  const finite = [pilot.rig.head.pos,pilot.rig.foot.pos,pilot.rig.head.vel,pilot.rig.foot.vel]
    .every(p=>Number.isFinite(p.x)&&Number.isFinite(p.y));
  return {
    cell:CELL,
    jumpHeight:jump.height,
    standing:jump.standing,
    restSpan:jump.restSpan,
    arcHit:!!arcHit,
    arcMiss:!arcMiss,
    finite,
    comps:pilot.comps.length,
    gates:pilot.gates.length,
    blocks:pilot.blocks.length,
  };
};
window.__COILFALL_EDITOR = {get proj(){return proj;}, get sim(){return sim;}, buildTscn, measureJump, deriveTuning, CELL};

/* ── 主循环（编辑态） ── */
function editorLoop(){
  if (!playing) drawEditor();
  requestAnimationFrame(editorLoop);
}
window.addEventListener('resize', ()=>fitView());

function renderAll(){
  renderBrushPanel(); renderParamsPanel(); renderRoomBar(); renderInspector(); setCursor(); fitView();
}
renderAll();
editorLoop();
