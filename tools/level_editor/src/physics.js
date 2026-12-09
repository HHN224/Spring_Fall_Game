/* ============================================================================
   物理：rig/coil_rig.gd + collision/*.gd + components/*.gd 的 JS 移植
   固定 240 Hz；所有长度单位都是像素，网格只影响摆放（CELL = 16）。
   ========================================================================== */

/* ── 圆形 vs 矩形（components/map_component.gd circle_rect） ─────────────── */
function circleRect(centre, radius, rect, skin=0){
  const cx = clamp(centre.x, rect.x, rect.x+rect.w);
  const cy = clamp(centre.y, rect.y, rect.y+rect.h);
  const dx = centre.x-cx, dy = centre.y-cy;
  const distance = Math.hypot(dx,dy);
  if (distance >= radius+skin) return null;
  let normal;
  if (distance <= 1e-5){
    const depths = [centre.x-rect.x, rect.x+rect.w-centre.x, centre.y-rect.y, rect.y+rect.h-centre.y];
    const nearest = Math.min(...depths);
    normal = [v(-1,0),v(1,0),v(0,-1),v(0,1)][depths.indexOf(nearest)];
    return {normal, penetration:radius+nearest, point:{...centre}, inside:true};
  }
  normal = v(dx/distance, dy/distance);
  return {normal, penetration:Math.max(radius-distance,0), point:v(cx,cy), inside:false};
}

/* 线段 vs 矩形（collision/geometry.gd） */
function segmentRect(ax, ay, bx, by, rect){
  const dx = bx-ax, dy = by-ay;
  let enter = 0, exit = 1;
  for (const [o,d,lo,hi] of [[ax,dx,rect.x,rect.x+rect.w],[ay,dy,rect.y,rect.y+rect.h]]){
    if (Math.abs(d) < 1e-6){ if (o < lo || o > hi) return false; }
    else {
      let t1 = (lo-o)/d, t2 = (hi-o)/d;
      if (t1 > t2){ const tmp = t1; t1 = t2; t2 = tmp; }
      enter = Math.max(enter,t1); exit = Math.min(exit,t2);
      if (enter > exit) return false;
    }
  }
  return true;
}

/* ── 调参派生（player/player_view.gd 的 layout_dimensions + rod 换算） ───── */
function deriveTuning(t){
  const headR = t.headRadius, footR = t.footRadius;
  const standSpan = Math.max(4, t.standHeight - headR - footR);
  const restLength = standSpan + FIXED.restPreload;
  const minLength = Math.max(headR+footR, t.crouchHeight - headR - footR);
  const rodSettle = clamp(FIXED.jumpAnchorRod - (t.jumpHeight - FIXED.jumpAnchorHeight)/FIXED.jumpPerRod,
    Math.max(FIXED.rodMin, minLength), FIXED.rodMax);
  const rodRetract = clamp(t.rodRetract, minLength, rodSettle);
  const smallJumpSpeed = Math.sqrt(2*t.gravity*Math.max(8,t.jumpHeight*0.5)/FIXED.smallJumpLift);
  return {
    ...t,
    cell:CELL,
    headRadius:headR, footRadius:footR, headMass:FIXED.headMass, footMass:FIXED.footMass,
    standSpan, restLength, minLength, maxLength:FIXED.maxLength,
    restStiffness:t.restStiffness, chargeRate:t.chargeRate,
    launchImpulse:t.launchImpulse*Math.max(0.2,t.jumpPower),
    walkSpeed:t.walkSpeed, groundAccel:t.groundAccel, groundBrake:t.groundBrake,
    rodSettle, rodRetract, rodMin:FIXED.rodMin, rodMax:FIXED.rodMax,
    smallJumpSpeed, splitImpulse:t.splitImpulse,
  };
}

/* ── 圆弧轨道几何（components/圆弧轨道/arc_track.gd） ────────────────────── */
function arcRadiusPx(c){ return Math.max(1, Math.round(c.e.params.radius_cells||4)) * CELL; }
function arcShape(c){ return Number(c.e.params.shape)|0; }
function arcPipe(c){ return Number(c.e.params.mode) === 1; }

function arcFrame(r, orientation){
  switch (orientation|0){
    case 1: return [v(r,0), v(-1,0), v(0,1)];
    case 2: return [v(0,r), v(1,0), v(0,-1)];
    case 3: return [v(r,r), v(-1,0), v(0,-1)];
    default: return [v(0,0), v(1,0), v(0,1)];
  }
}

function arcFeature(centre, radius, skin, point, fallback){
  const dx = centre.x-point.x, dy = centre.y-point.y;
  const d = Math.hypot(dx,dy);
  if (d >= radius+skin) return null;
  const normal = d > 1e-6 ? v(dx/d, dy/d) : fallback;
  return {hit:true, d, point, normal, penetration:Math.max(radius-d,0)};
}
function arcKeepNearer(best, cand){
  if (!cand) return best;
  if (!best || cand.d < best.d) return cand;
  return best;
}

/* 凸面：实体 = 象限内的四分之一圆盘。外表面 = 弧 + 两条直边。 */
function arcHillContact(centre, radius, corner, u1, u2, rArc, skin){
  const q = vsub(centre, corner);
  const a1 = vdot(q,u1), a2 = vdot(q,u2);
  const dist = vlen(q);
  const qh = dist > 1e-6 ? vscale(q,1/dist) : u1;
  const inQuadrant = a1 >= 0 && a2 >= 0;
  if (inQuadrant && dist <= rArc){
    let bestD = rArc-dist, bestAt = vadd(corner,vscale(qh,rArc)), bestDir = qh;
    if (a1 >= 0 && a1 <= rArc && a2 < bestD){ bestD = a2; bestAt = vadd(corner,vscale(u1,a1)); bestDir = vscale(u2,-1); }
    if (a2 >= 0 && a2 <= rArc && a1 < bestD){ bestD = a1; bestAt = vadd(corner,vscale(u2,a2)); bestDir = vscale(u1,-1); }
    return {normal:bestDir, penetration:radius+bestD, point:bestAt, inside:true};
  }
  let best = null;
  if (inQuadrant) best = arcFeature(centre, radius, skin, vadd(corner,vscale(qh,rArc)), qh);
  const seg1 = arcFeature(centre, radius, skin,
    vadd(corner, vscale(u1, clamp(a1,0,rArc))), a2 >= 0 ? vscale(u2,-1) : u2);
  best = arcKeepNearer(best, seg1);
  const seg2 = arcFeature(centre, radius, skin,
    vadd(corner, vscale(u2, clamp(a2,0,rArc))), a1 >= 0 ? vscale(u1,-1) : u1);
  best = arcKeepNearer(best, seg2);
  if (!best) return null;
  return {normal:best.normal, penetration:best.penetration, point:best.point, inside:false};
}

/* 凹面：实体 = 外接框里弧以外的远角区域，弧面向弧心凹。 */
function arcPipeContact(centre, radius, corner, u1, u2, rArc, skin){
  const q = vsub(centre, corner);
  const a1 = vdot(q,u1), a2 = vdot(q,u2);
  const dist = vlen(q);
  const qh = dist > 1e-6 ? vscale(q,1/dist) : u1;
  const inBox = a1 >= 0 && a2 >= 0 && a1 <= rArc && a2 <= rArc;
  const inQuadrant = a1 >= 0 && a2 >= 0;
  if (inBox && dist >= rArc){
    let bestD = dist-rArc, bestAt = vadd(corner,vscale(qh,rArc)), bestDir = vscale(qh,-1);
    if (rArc-a1 < bestD){
      bestD = rArc-a1;
      bestAt = vadd(corner, vadd(vscale(u1,rArc), vscale(u2,clamp(a2,0,rArc))));
      bestDir = u1;
    }
    if (rArc-a2 < bestD){
      bestD = rArc-a2;
      bestAt = vadd(corner, vadd(vscale(u2,rArc), vscale(u1,clamp(a1,0,rArc))));
      bestDir = u2;
    }
    return {normal:bestDir, penetration:radius+bestD, point:bestAt, inside:true};
  }
  let best = null;
  if (inQuadrant && dist < rArc)
    best = arcFeature(centre, radius, skin, vadd(corner,vscale(qh,rArc)), vscale(qh,-1));
  if (a1 > rArc)
    best = arcKeepNearer(best, arcFeature(centre, radius, skin,
      vadd(corner, vadd(vscale(u1,rArc), vscale(u2,clamp(a2,0,rArc)))), u1));
  if (a2 > rArc)
    best = arcKeepNearer(best, arcFeature(centre, radius, skin,
      vadd(corner, vadd(vscale(u2,rArc), vscale(u1,clamp(a1,0,rArc)))), u2));
  if (!best) return null;
  return {normal:best.normal, penetration:best.penetration, point:best.point, inside:false};
}

/* 组件入口：世界坐标圆心 → 局部 → 解析解 → 世界坐标。 */
function arcDeepestContact(c, centre, radius, skin=0){
  const origin = v(c.rect.x, c.rect.y);
  const r = arcRadiusPx(c);
  const local = vsub(centre, origin);
  let hit;
  if (arcShape(c) === 1){
    const pipe = arcPipe(c);
    const cc = pipe ? v(r,0) : v(r,r);
    const q = vsub(local,cc);
    const dist = vlen(q);
    const dir = dist > 1e-4 ? vscale(q,1/dist) : v(0,-1);
    if (pipe){
      if (q.y < -skin) return null;
      // 与 Godot 侧一致：只在自己的外接框内判定，否则框外的远点也会被
      // 当成「在凹面实体里」，一次接触就把人推到房间另一头。
      if (q.x < -r - skin || q.x > r + skin || q.y > r + skin) return null;
      if (dist + radius <= r + skin) return null;
      hit = {normal:vscale(dir,-1), penetration:dist+radius-r,
        point:vadd(cc,vscale(dir,r)), inside:dist>=r};
    } else {
      if (q.y > skin) return null;
      if (dist >= r + radius - skin) return null;
      hit = {normal:dir, penetration:r+radius-dist, point:vadd(cc,vscale(dir,r)), inside:dist<r};
    }
  } else {
    const [corner,u1,u2] = arcFrame(r, Number(c.e.params.orientation)|0);
    hit = arcPipe(c)
      ? arcPipeContact(local, radius, corner, u1, u2, r, skin)
      : arcHillContact(local, radius, corner, u1, u2, r, skin);
    if (!hit) return null;
  }
  hit.point = vadd(hit.point, origin);
  return hit;
}

/* ── 组件碰撞矩形 ───────────────────────────────────────────────────────── */
function oneWayRect(c){
  const r = c.rect;
  const face = Number(c.e.params.solid_face)|0;
  const th = 16;
  if (face === 1) return {x:r.x, y:r.y+r.h-Math.min(th,r.h), w:r.w, h:Math.min(th,r.h)};
  if (face === 2) return {x:r.x, y:r.y, w:Math.min(th,r.w), h:r.h};
  if (face === 3) return {x:r.x+r.w-Math.min(th,r.w), y:r.y, w:Math.min(th,r.w), h:r.h};
  return {x:r.x, y:r.y, w:r.w, h:Math.min(th,r.h)};
}

function pistonAxisDir(c){
  switch (Number(c.e.params.axis)|0){
    case 1: return v(0,1);
    case 2: return v(-1,0);
    case 3: return v(1,0);
    default: return v(0,-1);
  }
}
function pistonRodRect(c){
  const r = c.rect;
  const dir = pistonAxisDir(c);
  const travel = Math.max(Number(c.e.params.stroke)||12,1)*CELL*Math.max(c.pistonExtension||0,0);
  const t = Math.max(travel,2);
  if (Math.abs(dir.y) > 0.5){
    const width = Math.min(r.w,46);
    const x = r.x + r.w*0.5 - width*0.5;
    const y = dir.y < 0 ? r.y - t : r.y + r.h;
    return {x,y,w:width,h:t};
  }
  const height = Math.min(r.h,46);
  const y = r.y + r.h*0.5 - height*0.5;
  const x = dir.x < 0 ? r.x - t : r.x + r.w;
  return {x,y,w:t,h:height};
}

function compCollisionRects(c){
  switch (c.type){
    case 'trampoline': return [{x:c.rect.x,y:c.rect.y,w:c.rect.w,h:18}];
    case 'ice': case 'conveyor': return [{x:c.rect.x,y:c.rect.y,w:c.rect.w,h:16}];
    case 'goal': return [{x:c.rect.x,y:c.rect.y,w:c.rect.w,h:12}];
    case 'one_way': return [oneWayRect(c)];
    case 'piston': return [c.rect, pistonRodRect(c)];
    default: return [c.rect];
  }
}

function compDeepestContact(c, centre, radius, skin=0){
  if (c.type === 'arc') return arcDeepestContact(c, centre, radius, skin);
  let best = null, bestRect = null;
  for (const rect of compCollisionRects(c)){
    const info = circleRect(centre, radius, rect, skin);
    if (!info) continue;
    if (!best || info.penetration > best.penetration){ best = info; bestRect = rect; }
  }
  if (best) best.rect = bestRect;
  return best;
}

/* ── 身体 ────────────────────────────────────────────────────────────────── */
function makeBody(x, y, radius, mass, grounded=false){
  return {
    pos:v(x,y), vel:v(0,0), radius, mass, grounded,
    traction:1, brake:1, speedScale:1, carried:v(0,0), drag:0, gscale:1, surface:'',
    contactNormal:v(0,0), support:false, supportNormal:v(0,0), supportTilts:false,
    stuck:null, stuckPoint:v(0,0), stuckNormal:v(0,0), stickCool:0, pullTime:0, stickHold:210,
  };
}
function isStuck(b){ return b.stuck !== null; }
function offerSupport(body, normal, tilts){
  if (body.support && body.supportTilts && !tilts) return;
  body.support = true;
  body.supportNormal = normal;
  body.supportTilts = tilts;
}

/* ── 主模拟 ─────────────────────────────────────────────────────────────── */
class Sim {
  constructor(tuning = proj.tuning){
    this.applyTuning(tuning);
    this.comps = []; this.terrain = []; this.gates = []; this.blocks = []; this.spawns = []; this.goals = [];
    this.rig = null;
    this.broken = 0;
    this.completed = false;
    this.dialogOpen = false;
    this.dialogSpeaker = '';
    this.dialogLines = [];
    this.dialogIndex = 0;
    this.talkTarget = null;
    this.springBlocked = 0;
    this.fDown = false; this.fHold = 0; this.fTriggered = false;
    this.lastRelease = null;
    this.activeRoom = activeRoom;
    // 导出的场景根节点写 finish_on_dock_contact = true；网页预览跟导出保持一致。
    this.finishOnDock = true;
  }

  applyTuning(t = proj.tuning){ this.tuning = deriveTuning(t); }

  /* ── 建关 ── */
  build(){
    const C = this.tuning.cell;
    this.terrain = []; this.gates = []; this.comps = []; this.blocks = []; this.spawns = []; this.goals = [];
    proj.rooms.forEach((room, ri) => {
      for (const e of room.entities){
        const full = entityRect(e, ri);
        const rect = {x:full.x, y:full.y, w:full.w, h:full.h};
        const p = e.params || {};
        if (e.type === 'spawn'){
          this.spawns.push({roomIdx:ri, x:e.cx*C, y:e.cy*C});
          continue;
        }
        if (e.type === 'gate'){
          this.gates.push({e, roomIdx:ri, need:Number(p.break_energy ?? 250), rect, broken:false});
          this.terrain.push({rect, gate:this.gates.length-1, dock:false});
          continue;
        }
        if (e.type === 'dock'){
          this.terrain.push({rect, gate:-1, dock:true});
          continue;
        }
        if (KINDS[e.type].kind !== undefined){
          this.terrain.push({rect, gate:-1, dock:false});
          continue;
        }
        if (e.type === 'pushable'){
          this.blocks.push({e, roomIdx:ri, x:rect.x, y:rect.y, w:rect.w, h:rect.h,
            homeX:rect.x, homeY:rect.y, vx:0, vy:0, mass:Number(p.mass ?? 1),
            friction:Number(p.friction ?? 1400), pushScale:Number(p.push_scale ?? 0.85),
            frozen:!!p.frozen, active:p.active !== false, grounded:false, landedSpeed:0,
            clock:0, landedAt:v(rect.x+rect.w*0.5, rect.y+rect.h)});
          continue;
        }
        this.comps.push(this.mkComp(e, rect, ri));
      }
    });
    this.broken = 0;
    this.completed = false;
    this.resetComponents();
    this.resetBlocks();
  }

  mkComp(e, rect, ri){
    const p = e.params || {};
    const c = {
      type:e.type, e, rect, roomIdx:ri,
      active:p.active !== false, active0:p.active !== false, retired:false,
      channel:String(p.channel || ''), clock:0,
      broken:false, respawnLeft:0, cracks:0, hitFlash:0, shatterT:0, shattered:false,
      triggered:false, pressed:0, releaseLeft:0, flash:0,
      pistonExtension:0, pistonLastExtension:0, pistonCycle:0, pistonPowered:false,
      flipped:false, squash:0, firedAt:-99, lit:false, near:false, talked:false,
      occupancy:0,
    };
    if (c.type === 'piston'){
      c.pistonPowered = Number(p.mode) === 0;
      c.pistonCycle = Number(p.mode) === 0 ? (Number(p.phase)||0) % 1 : 0;
    }
    if (c.type === 'goal') this.goals.push(c);
    return c;
  }

  resetComponents(){
    for (const c of this.comps){
      c.active = c.active0;
      c.retired = false;
      c.clock = 0;
      c.broken = false; c.respawnLeft = 0; c.cracks = 0; c.hitFlash = 0;
      c.shatterT = 0; c.shattered = false;
      c.triggered = false; c.pressed = 0; c.releaseLeft = 0; c.flash = 0;
      c.flipped = false; c.squash = 0; c.firedAt = -99; c.lit = false;
      c.near = false; c.talked = false; c.pistonLastExtension = 0;
      if (c.type === 'piston'){
        c.pistonExtension = 0;
        c.pistonPowered = Number(c.e.params.mode) === 0;
        c.pistonCycle = Number(c.e.params.mode) === 0 ? (Number(c.e.params.phase)||0) % 1 : 0;
      }
    }
  }
  resetBlocks(){
    for (const b of this.blocks){
      b.x = b.homeX; b.y = b.homeY; b.vx = 0; b.vy = 0;
      b.active = b.e.params.active !== false;
      b.grounded = false; b.landedSpeed = 0; b.clock = 0;
    }
  }

  /* ── 开始试玩某一间房 ── */
  startAt(idx){
    this.activeRoom = idx;
    let broken = 0;
    for (const g of this.gates){
      g.broken = g.roomIdx < idx;
      if (g.broken) broken++;
    }
    this.broken = broken;
    this.completed = false;
    this.dialogOpen = false;
    this.talkTarget = null;
    this.resetComponents();
    this.resetBlocks();
    this.placePlayer(idx);
  }

  placePlayer(idx = this.activeRoom){
    const C = this.tuning.cell;
    const room = proj.rooms[idx];
    const spawn = this.spawns.find(s => s.roomIdx === idx) || {x:3*C, y:(room.rows-1)*C};
    this.place(spawn.x, spawn.y - this.tuning.footRadius);
  }

  place(x, y){
    const t = this.tuning;
    this.rig = {
      head:makeBody(x, y-t.standSpan, t.headRadius, t.headMass, false),
      foot:makeBody(x, y, t.footRadius, t.footMass, false),
      charging:false, charge:0, tucked:false,
      facing:1, releaseGlow:0, airRelease:false,
      rod:false, rodLength:t.restLength, rodPending:false,
      split:false, control:0, reeling:false, ropeLength:0, reelTime:0, reelAnchor:v(x,y),
      postureUp:v(0,-1),
      prevSpan:v(0,t.standSpan),
    };
    this.lastRelease = null;
    this.fDown = false; this.fHold = 0; this.fTriggered = false;
  }

  respawn(full=false){
    if (full){
      for (const g of this.gates) g.broken = false;
      this.broken = 0;
    }
    this.completed = false;
    this.dialogOpen = false;
    this.resetComponents();
    this.resetBlocks();
    this.placePlayer(this.activeRoom);
  }

  setUpForRoom(idx){
    let broken = 0;
    for (const g of this.gates){
      g.broken = g.roomIdx < idx;
      if (g.broken) broken++;
    }
    this.broken = broken;
  }

  /* ── F / 空格 / 对话（事件型输入） ── */
  fKeyDown(){
    if (!this.rig || this.rig.reeling) return;
    this.fDown = true; this.fHold = 0;
    if (!this.rig.split){
      this.fTriggered = true;
      this.toggleSplit();
    }
  }
  fKeyUp(){
    const triggered = this.fTriggered;
    this.fDown = false; this.fHold = 0; this.fTriggered = false;
    if (triggered || !this.rig || !this.rig.split || this.rig.reeling) return;
    this.rig.control = this.rig.control === 0 ? 1 : 0;
  }
  tickFHold(dt){
    if (!this.fDown || this.fTriggered || !this.rig || !this.rig.split || this.rig.reeling) return;
    this.fHold += dt;
    if (this.fHold >= FIXED.fHoldTime){
      this.fTriggered = true;
      this.toggleSplit();
    }
  }

  toggleSplit(){
    const rig = this.rig;
    if (!rig) return false;
    if (rig.split){
      if (rig.reeling) this.finishReel();
      else this.startReel();
      return true;
    }
    const span = vsub(rig.foot.pos, rig.head.pos);
    const axis = vlen(span) > 1e-4 ? vnorm(span) : v(0,1);
    rig.split = true;
    rig.charging = false; rig.charge = 0; rig.rod = false; rig.rodPending = false;
    rig.head.vel = vsub(rig.head.vel, vscale(axis, this.tuning.splitImpulse/rig.head.mass));
    rig.foot.vel = vadd(rig.foot.vel, vscale(axis, this.tuning.splitImpulse/rig.foot.mass));
    return true;
  }

  startReel(){
    const rig = this.rig;
    rig.reeling = true;
    rig.reelTime = 0;
    rig.ropeLength = vdist(rig.foot.pos, rig.head.pos);
    rig.reelAnchor = (rig.control === 0 ? rig.foot : rig.head).pos;
    rig.charging = false; rig.charge = 0; rig.tucked = false;
    rig.rod = false; rig.rodPending = false;
  }

  reelStep(dt){
    const rig = this.rig;
    if (!rig.reeling) return;
    rig.reelTime += dt;
    rig.ropeLength = Math.max(rig.ropeLength - FIXED.reelSpeed*dt, 0);
    if (rig.reelTime >= FIXED.reelTimeout){
      rig.reeling = false; rig.ropeLength = 0; rig.reelTime = 0;
      return;
    }
    if (vdist(rig.foot.pos, rig.head.pos) <= this.tuning.restLength && this.sightClear()){
      this.finishReel();
    }
  }

  finishReel(){
    const rig = this.rig;
    rig.reeling = false; rig.split = false; rig.ropeLength = 0; rig.reelTime = 0;
    rig.charging = false; rig.charge = 0; rig.rod = false; rig.rodPending = false;
    rig.releaseGlow = 0;
    this.assembleUpright();
  }

  sightClear(){
    if (!this.rig) return true;
    return !this.sightBlocked(this.rig.head.pos, this.rig.foot.pos, 2);
  }

  sightBlocked(from, to, radius){
    if (vdist(from,to) < 0.5) return false;
    const grow = Math.max(radius,1);
    for (const s of this.terrain){
      if (s.gate >= 0 && s.gate < this.broken) continue;
      if (segmentRect(from.x,from.y,to.x,to.y,{x:s.rect.x-grow,y:s.rect.y-grow,w:s.rect.w+grow*2,h:s.rect.h+grow*2})) return true;
    }
    for (const c of this.comps){
      if (!c.active || c.retired || c.type === 'pushable') continue;
      if (!this.blocksBodies(c)) continue;
      if (c.type === 'one_way') continue;
      for (const rect of (c.type === 'arc' ? [c.rect] : compCollisionRects(c))){
        if (segmentRect(from.x,from.y,to.x,to.y,{x:rect.x-grow,y:rect.y-grow,w:rect.w+grow*2,h:rect.h+grow*2})) return true;
      }
    }
    return false;
  }

  assembleUpright(){
    const rig = this.rig;
    let upright = v(0,-1);
    if (rig.foot.support && vlen(rig.foot.supportNormal) > 0.5 && rig.foot.supportNormal.y < -0.6)
      upright = vnorm(rig.foot.supportNormal);
    const dir = vsub(rig.head.pos, rig.foot.pos);
    if (vlen(dir) > 1e-3 && vdot(vnorm(dir),upright) >= 0.55) return;
    const anchor = rig.control === 0 ? rig.foot.pos : rig.head.pos;
    const moving = rig.control === 0 ? rig.head : rig.foot;
    const target = rig.control === 0
      ? vadd(anchor, vscale(upright, this.tuning.restLength))
      : vsub(anchor, vscale(upright, this.tuning.restLength));
    if (this.sightBlocked(anchor, target, moving.radius)) return;
    if (rig.control === 0) rig.head.pos = target;
    else rig.foot.pos = target;
    rig.head.vel = v(0,0); rig.foot.vel = v(0,0);
    rig.postureUp = upright;
  }

  ropeConstraint(){
    const rig = this.rig;
    if (rig.reeling){
      if (!this.sightClear()) return;
      const anchored = rig.control === 0 ? rig.foot : rig.head;
      const reeled = rig.control === 0 ? rig.head : rig.foot;
      const vec = vsub(anchored.pos, reeled.pos);
      const dist = vlen(vec);
      if (dist <= rig.ropeLength || dist <= 1e-4) return;
      const dir = vscale(vec,1/dist);
      reeled.pos = vadd(reeled.pos, vscale(dir, dist-rig.ropeLength));
      const away = vdot(reeled.vel, vscale(dir,-1));
      if (away > 0) reeled.vel = vadd(reeled.vel, vscale(dir,away));
      return;
    }
    const span = vsub(rig.foot.pos, rig.head.pos);
    const dist = vlen(span);
    if (dist <= rig.ropeLength || dist <= 1e-4) return;
    const axis = vscale(span,1/dist);
    const headInv = isStuck(rig.head) ? 0 : 1/rig.head.mass;
    const footInv = isStuck(rig.foot) ? 0 : 1/rig.foot.mass;
    const total = headInv+footInv;
    if (total <= 0) return;
    const correction = vscale(axis, dist-rig.ropeLength);
    rig.head.pos = vadd(rig.head.pos, vscale(correction, headInv/total));
    rig.foot.pos = vsub(rig.foot.pos, vscale(correction, footInv/total));
    const outward = vdot(vsub(rig.foot.vel, rig.head.vel), axis);
    if (outward > 0){
      rig.head.vel = vadd(rig.head.vel, vscale(axis, outward*headInv/total));
      rig.foot.vel = vsub(rig.foot.vel, vscale(axis, outward*footInv/total));
    }
  }

  holdAnchoredBody(){
    const rig = this.rig;
    const anchored = rig.control === 0 ? rig.foot : rig.head;
    anchored.pos = rig.reelAnchor;
    anchored.vel = v(0,0);
  }

  holdRod(){
    const rig = this.rig;
    const span = vsub(rig.foot.pos, rig.head.pos);
    const distance = vlen(span);
    const axis = distance > 1e-3 ? vscale(span,1/distance) : v(0,1);
    const headInv = isStuck(rig.head) ? 0 : 1/rig.head.mass;
    const footInv = isStuck(rig.foot) ? 0 : 1/rig.foot.mass;
    const total = headInv+footInv;
    if (total <= 0) return;
    if (distance > rig.rodLength){
      const correction = vscale(axis, distance-rig.rodLength);
      rig.head.pos = vadd(rig.head.pos, vscale(correction, headInv/total));
      rig.foot.pos = vsub(rig.foot.pos, vscale(correction, footInv/total));
      const outward = vdot(vsub(rig.foot.vel, rig.head.vel), axis);
      if (outward > 0){
        rig.head.vel = vadd(rig.head.vel, vscale(axis, outward*headInv/total));
        rig.foot.vel = vsub(rig.foot.vel, vscale(axis, outward*footInv/total));
      }
    } else {
      rig.rodLength = distance;
    }
  }

  limitLength(){
    const t = this.tuning, rig = this.rig;
    const span = vsub(rig.foot.pos, rig.head.pos);
    const length = vlen(span);
    const error = length - clamp(length, t.minLength, t.maxLength);
    if (Math.abs(error) <= 0.01) return;
    const axis = length > 1e-3 ? vscale(span,1/length) : v(0,1);
    const correction = vscale(axis, clamp(error,-12,12));
    const headInv = isStuck(rig.head) ? 0 : 1/rig.head.mass;
    const footInv = isStuck(rig.foot) ? 0 : 1/rig.foot.mass;
    const total = headInv+footInv;
    if (total <= 0) return;
    rig.head.pos = vadd(rig.head.pos, vscale(correction, headInv/total));
    rig.foot.pos = vsub(rig.foot.pos, vscale(correction, footInv/total));
    const relative = vdot(vsub(rig.foot.vel, rig.head.vel), axis);
    if (error*relative > 0){
      const impulse = relative/total;
      rig.head.vel = vadd(rig.head.vel, vscale(axis, impulse*headInv));
      rig.foot.vel = vsub(rig.foot.vel, vscale(axis, impulse*footInv));
    }
  }

  separateBodies(){
    const rig = this.rig, t = this.tuning;
    const delta = vsub(rig.foot.pos, rig.head.pos);
    const distance = vlen(delta);
    const minimum = rig.head.radius + rig.foot.radius;
    const headInv = isStuck(rig.head) ? 0 : 1/rig.head.mass;
    const footInv = isStuck(rig.foot) ? 0 : 1/rig.foot.mass;
    const total = headInv+footInv;
    if (total <= 0) return;
    const axis = distance > 1e-4 ? vscale(delta,1/distance) : v(0,1);
    let corrected = null;
    if (distance < minimum){
      rig.head.pos = vsub(rig.head.pos, vscale(axis, (minimum-distance)*headInv/total));
      rig.foot.pos = vadd(rig.foot.pos, vscale(axis, (minimum-distance)*footInv/total));
      corrected = axis;
    } else {
      const path = vsub(delta, rig.prevSpan);
      const lengthSq = vdot(path,path);
      if (lengthSq < 1e-6) return;
      const tt = clamp(-vdot(rig.prevSpan,path)/lengthSq, 0, 1);
      const closest = vadd(rig.prevSpan, vscale(path,tt));
      if (vlen(closest) >= minimum || vlen(rig.prevSpan) < minimum) return;
      const back = vnorm(rig.prevSpan);
      const adjust = vsub(vscale(back,minimum), delta);
      rig.head.pos = vsub(rig.head.pos, vscale(adjust, headInv/total));
      rig.foot.pos = vadd(rig.foot.pos, vscale(adjust, footInv/total));
      corrected = back;
    }
    if (!corrected) return;
    const closing = vdot(vsub(rig.foot.vel, rig.head.vel), corrected);
    if (closing < 0){
      const impulse = -closing/total;
      rig.head.vel = vsub(rig.head.vel, vscale(corrected, impulse*headInv));
      rig.foot.vel = vadd(rig.foot.vel, vscale(corrected, impulse*footInv));
    }
  }

  /* ── 粘性 ── */
  tickSticky(dt, steer){
    const rig = this.rig;
    for (const body of [rig.head, rig.foot]){
      if (!isStuck(body)){
        if (body.stuck !== null) body.stuck = null;
        continue;
      }
      const other = body === rig.head ? rig.foot : rig.head;
      const stretch = vdist(other.pos, body.pos);
      if (stretch > body.stickHold){
        this.releaseBody(body, 0.25, 'snap');
        continue;
      }
      if (Math.abs(body.stuckNormal.x) > 0.5 && steer*body.stuckNormal.x > 0.3){
        body.pullTime += dt;
        const peel = Number(body.stuck.e.params.peel_time ?? 0.10);
        if (body.pullTime > peel) this.releaseBody(body, 0.15, 'peel');
      } else body.pullTime = 0;
    }
  }
  releaseBody(body, cooldown, reason){
    if (!isStuck(body)){ body.stuck = null; return; }
    this.lastRelease = {point:{...body.stuckPoint}, normal:{...body.stuckNormal}, reason};
    body.stuck = null; body.stuckPoint = v(0,0); body.stuckNormal = v(0,0);
    body.stickCool = cooldown; body.pullTime = 0;
  }
  stick(body, at, normal, panel, hold){
    if (isStuck(body) || body.stickCool > 0) return false;
    body.stuck = panel;
    body.stuckPoint = {...at};
    body.stuckNormal = {...normal};
    body.stickHold = hold;
    body.vel = v(0,0);
    body.grounded = true;
    return true;
  }

  /* ── 姿态 / 曲面移动 ── */
  updatePosture(dt){
    const rig = this.rig;
    let target = v(0,-1), supported = false;
    if (rig.foot.support && vlen(rig.foot.supportNormal) > 0){
      target = rig.foot.supportNormal; supported = true;
    } else if (rig.head.support && vlen(rig.head.supportNormal) > 0){
      target = rig.head.supportNormal; supported = true;
    }
    if (supported){ rig.postureUp = target; return; }
    const rate = 0.0; // rig/coil_rig.gd: AIR_REALIGN_RATE = 0
    if (rate > 0){
      const from = rig.postureUp;
      if (vlen(from) > 1e-6 && vlen(target) > 1e-6){
        let step = Math.atan2(from.x*target.y-from.y*target.x, vdot(from,target));
        step = clamp(step, -rate*dt, rate*dt);
        rig.postureUp = vnorm(vrot(from, step));
      }
    }
  }

  curvedTraction(foot, normal, steer, brace, dt){
    const tangent = vrot(normal, Math.PI/2*this.rig.facing);
    let vt = vdot(foot.vel, tangent);
    const vn = vdot(foot.vel, normal);
    if (brace){
      vt = moveToward(vt, 0, 2600*foot.brake*dt);
    } else if (steer !== 0){
      const target = steer*this.tuning.walkSpeed*foot.speedScale;
      const sameWay = vt*steer > 0;
      if (!(sameWay && Math.abs(vt) > Math.abs(target)))
        vt = moveToward(vt, target, 650*foot.traction*dt);
    } else {
      vt = moveToward(vt, 0, FIXED.curvedFriction*foot.brake*dt);
    }
    foot.vel = vadd(vscale(tangent,vt), vscale(normal,vn));
  }

  smallJump(){
    const rig = this.rig;
    if (!rig || rig.charging || rig.tucked || rig.rod) return false;
    if (rig.split){
      if (rig.reeling) return false;
      const body = rig.control === 1 ? rig.head : rig.foot;
      if (!(body.grounded || body.support)) return false;
      body.vel.y = Math.min(body.vel.y, -this.tuning.smallJumpSpeed);
      rig.releaseGlow = 0.10;
      return true;
    }
    if (!(rig.foot.grounded || rig.foot.support)) return false;
    rig.head.vel.y = Math.min(rig.head.vel.y, -this.tuning.smallJumpSpeed);
    rig.foot.vel.y = Math.min(rig.foot.vel.y, -this.tuning.smallJumpSpeed);
    rig.rodPending = false;
    rig.releaseGlow = 0.10;
    return true;
  }

  /* ── 一帧 ── */
  step(dt, keys = KEYS){
    this.tickFHold(dt);
    this.tickComponents(dt);
    this.tickBlocks(dt);
    const steer = (keys.KeyA||keys.ArrowLeft ? -1 : 0) + (keys.KeyD||keys.ArrowRight ? 1 : 0);
    const hold = !!(keys.KeyS||keys.ArrowDown);
    const retract = !!(keys.KeyC);
    this.rigStep(dt, steer, hold, retract);
    this.refreshTalkTarget();
    this.springBlocked = Math.max(0, this.springBlocked - dt);
  }

  rigStep(dt, steer, hold, retract){
    const t = this.tuning, rig = this.rig;
    if (!rig) return;
    rig.releaseGlow = Math.max(rig.releaseGlow-dt, 0);
    rig.head.stickCool = Math.max(rig.head.stickCool-dt, 0);
    rig.foot.stickCool = Math.max(rig.foot.stickCool-dt, 0);
    const span = vsub(rig.foot.pos, rig.head.pos);
    const spanLen = vlen(span);
    const axis = spanLen > 1e-6 ? vscale(span,1/spanLen) : v(0,1);
    const compression = clamp((t.restLength-spanLen)/Math.max(t.restLength-t.minLength,1),0,1);
    this.updatePosture(dt);
    this.tickSticky(dt, steer);
    rig.prevSpan = vsub(rig.foot.pos, rig.head.pos);
    let headStuck = isStuck(rig.head), footStuck = isStuck(rig.foot);

    if (rig.split){
      this.reelStep(dt);
      if (rig.reeling){
        const anchored = rig.control === 0 ? rig.foot : rig.head;
        const reeled = rig.control === 0 ? rig.head : rig.foot;
        anchored.vel = v(0,0);
        if (Math.abs(steer) > 0.01)
          reeled.vel.x = moveToward(reeled.vel.x, steer*260, 1500*dt);
        steer = 0;
      } else if (rig.control === 1){
        if (Math.abs(steer) > 0.01)
          rig.head.vel.x = moveToward(rig.head.vel.x, steer*260, 900*dt);
        steer = 0;
      }
      rig.charging = false; rig.charge = 0; rig.tucked = false;
      rig.rod = false; rig.rodPending = false;
    } else if (hold){
      const load = (headStuck || footStuck) ? Math.max(compression,0.55) : compression;
      rig.charge = Math.min(rig.charge + dt*t.chargeRate*Math.min(load*1.5,1), 1);
    } else if (rig.charging){
      const amount = rig.charge*(0.4+0.6*compression);
      if (amount > 0.035){
        const impulse = vscale(axis, t.launchImpulse*amount);
        if (headStuck && !footStuck){
          rig.foot.vel = vadd(rig.foot.vel, vscale(impulse, 1/rig.foot.mass + 1/rig.head.mass));
        } else if (footStuck && !headStuck){
          rig.head.vel = vsub(rig.head.vel, vscale(impulse, 1/rig.head.mass + 1/rig.foot.mass));
        } else {
          rig.head.vel = vsub(rig.head.vel, vscale(impulse, 1/rig.head.mass));
          rig.foot.vel = vadd(rig.foot.vel, vscale(impulse, 1/rig.foot.mass));
        }
        rig.airRelease = !(rig.foot.support || rig.head.support);
        rig.releaseGlow = 0.20;
        rig.rodPending = !rig.airRelease;
      }
      rig.charge = 0;
    }
    if (!rig.split){
      rig.charging = hold;
      rig.tucked = retract && !hold;
    }

    if (rig.rod && (hold || rig.foot.grounded || rig.head.grounded || rig.foot.support || rig.head.support))
      rig.rod = false;
    let lockNow = false;
    if (rig.rodPending && !(rig.foot.grounded || rig.head.grounded || rig.foot.support || rig.head.support) && !hold){
      lockNow = spanLen >= t.restLength && vdot(vsub(rig.foot.vel,rig.head.vel),axis) <= 0;
    }
    if (lockNow){
      rig.rod = true;
      rig.rodLength = clamp(spanLen, t.rodMin, t.rodMax);
      rig.rodPending = false;
    }
    if (rig.rodPending && (rig.foot.grounded || rig.head.grounded || rig.foot.support || rig.head.support)
        && rig.releaseGlow <= 0){
      rig.rodPending = false;
    }
    if (rig.rod){
      const settle = rig.tucked ? t.rodRetract : t.rodSettle;
      const speed = rig.tucked ? FIXED.rodContractSpeed : FIXED.rodSettleSpeed;
      if (rig.rodLength > settle) rig.rodLength = Math.max(settle, rig.rodLength-speed*dt);
    }
    if (retract && (headStuck || footStuck) && !hold){
      if (headStuck) this.releaseBody(rig.head, 0.18, 'retract');
      if (footStuck) this.releaseBody(rig.foot, 0.18, 'retract');
      headStuck = false; footStuck = false;
    }

    let target = t.restLength, stiffness = t.restStiffness, damping = 2.6;
    if (rig.charging){ target = t.minLength; stiffness = 150; damping = 12; }
    else if (rig.tucked){ target = t.minLength+2; stiffness = 185; damping = 10; }
    const relative = vsub(rig.foot.vel, rig.head.vel);
    let force = v(0,0);
    if (!rig.split){
      let axial = clamp(stiffness*(spanLen-target)+damping*vdot(relative,axis), -40000, 40000);
      if (rig.rod) axial = 0;
      let lateral = v(1,0);
      if (rig.foot.support && rig.foot.supportTilts) lateral = vrot(rig.foot.supportNormal, Math.PI/2);
      else if (rig.head.support && rig.head.supportTilts) lateral = vrot(rig.head.supportNormal, Math.PI/2);
      else if (!rig.foot.support && !rig.head.support) lateral = vrot(rig.postureUp, Math.PI/2);
      force = vadd(vscale(axis,axial), vscale(lateral, vdot(span,lateral)*180 + vdot(relative,lateral)*9));
    }
    rig.head.vel = vadd(rig.head.vel,
      vadd(vscale(v(0,t.gravity*rig.head.gscale),dt), vscale(force,dt/rig.head.mass)));
    rig.foot.vel = vadd(rig.foot.vel,
      vadd(vscale(v(0,t.gravity*rig.foot.gscale),dt), vscale(force,-dt/rig.foot.mass)));

    if (steer !== 0) rig.facing = Math.sign(steer);
    const curved = rig.foot.support && rig.foot.supportTilts
      && vlen(rig.foot.supportNormal) > 0 && Math.abs(rig.foot.supportNormal.x) > 0.001;
    if (rig.foot.grounded && !isStuck(rig.foot)){
      const normal = (rig.foot.support && vlen(rig.foot.supportNormal) > 0) ? rig.foot.supportNormal : v(0,-1);
      if (curved){
        this.curvedTraction(rig.foot, rig.foot.supportNormal, steer, rig.charging, dt);
      } else if (Math.abs(normal.x) > 0.001){
        this.curvedTraction(rig.foot, normal, steer, rig.charging, dt);
      } else {
        const traction = steer !== 0 ? t.groundAccel*rig.foot.traction : t.groundBrake*rig.foot.brake;
        const top = steer*t.walkSpeed*rig.foot.speedScale + rig.foot.carried.x;
        rig.foot.vel.x = moveToward(rig.foot.vel.x, top, traction*dt);
        if (Math.abs(rig.foot.carried.y) > 0.5)
          rig.foot.vel.y = moveToward(rig.foot.vel.y, rig.foot.carried.y, traction*dt);
      }
    } else if (curved && !isStuck(rig.foot)){
      this.curvedTraction(rig.foot, rig.foot.supportNormal, steer, rig.charging, dt);
    } else {
      rig.foot.vel.x = (rig.foot.vel.x + steer*440*dt)*(1-0.25*dt);
    }
    if (!rig.head.grounded && !isStuck(rig.head)) rig.head.vel.x += steer*200*dt;

    for (const body of [rig.head, rig.foot]){
      if (body.drag > 0){
        const k = 1+body.drag*dt;
        body.vel = vscale(body.vel,1/k);
      }
      const maxH = (!(rig.foot.grounded || rig.head.grounded) || rig.releaseGlow > 0)
        ? FIXED.airHorizontal : FIXED.groundHorizontal;
      body.vel = vclamp(body.vel, v(-maxH,-2200), v(maxH,2400));
      body.grounded = false;
      body.contactNormal = v(0,0);
      body.support = false;
      body.supportNormal = v(0,0);
      body.supportTilts = false;
      if (isStuck(body)){
        body.pos = {...body.stuckPoint};
        body.vel = v(0,0);
        body.grounded = true;
        continue;
      }
      let next = vadd(body.pos, vscale(body.vel,dt));
      next = this.springBlock(body, body.pos, next);
      body.pos = next;
      this.collide(body, true);
    }
    for (let pass = 0; pass < 3; pass++){
      if (rig.split){
        if (rig.reeling){
          this.holdAnchoredBody();
          this.ropeConstraint();
        }
        this.separateBodies();
        if (rig.reeling) this.holdAnchoredBody();
      } else {
        if (rig.rod) this.holdRod();
        this.separateBodies();
        this.limitLength();
      }
      for (const body of [rig.head, rig.foot]) if (!isStuck(body)) this.collide(body, false);
    }
  }

  /* ── 弹簧不能拽穿实体方块 ── */
  springBlock(body, from, to){
    const other = body === this.rig.head ? this.rig.foot.pos : this.rig.head.pos;
    for (const c of this.comps){
      if (!c.active || c.retired || c.type === 'pushable' || !this.blocksSpring(c)) continue;
      for (const piece of compCollisionRects(c)){
        const rect = {x:piece.x+3, y:piece.y+3, w:piece.w-6, h:piece.h-6};
        if (rect.w <= 0 || rect.h <= 0) continue;
        if (segmentRect(to.x,to.y,other.x,other.y,rect) && !segmentRect(from.x,from.y,other.x,other.y,rect)){
          this.springBlocked = 0.12;
          const slideX = v(to.x, from.y);
          if (!segmentRect(slideX.x,slideX.y,other.x,other.y,rect)) return slideX;
          const slideY = v(from.x, to.y);
          if (!segmentRect(slideY.x,slideY.y,other.x,other.y,rect)) return slideY;
          return v(from.x, from.y);
        }
      }
    }
    return to;
  }

  blocksBodies(c){
    if (!c.active || c.retired) return false;
    if (c.type === 'damping' || c.type === 'talk') return false;
    if (c.type === 'breakable') return !c.broken;
    return true;
  }
  blocksSpring(c){ return c.type === 'solid_block' && c.active && !c.retired; }
  compSkin(c){
    if (c.type === 'trampoline' || c.type === 'ice' || c.type === 'conveyor') return 1;
    if (c.type === 'impact_plate') return 1.5;
    return 0;
  }

  /* ── 碰撞主入口：组件 → 物块 → 地形 ── */
  collide(body, allowImpact){
    const t = this.tuning;
    if (allowImpact){
      body.traction = 1; body.brake = 1; body.speedScale = 1;
      body.carried = v(0,0); body.surface = ''; body.drag = 0; body.gscale = 1;
    }
    for (const c of this.comps){
      if (!this.blocksBodies(c)) continue;
      const info = compDeepestContact(c, body.pos, body.radius, this.compSkin(c));
      if (!info || !this.acceptHit(c, body, info)) continue;
      const normal = info.normal;
      const incoming = vdot(body.vel, normal);
      const speed = allowImpact ? Math.max(-incoming,0) : 0;
      const energy = 0.5*body.mass*speed*speed/GRAV_ENERGY;
      if (allowImpact){
        this.onImpact(c, body, info, speed, energy);
        if (!this.blocksBodies(c)) continue;
      }
      body.pos = vadd(body.pos, vscale(normal, info.penetration));
      if (incoming < 0){
        let bounce = (allowImpact && incoming < -220) ? 0.12 : 0;
        if (c.type === 'trampoline') bounce = 0;
        body.vel = vsub(body.vel, vscale(normal, incoming*(1+bounce)));
      }
      if (normal.y < -0.65){
        body.grounded = true;
        offerSupport(body, normal, this.tiltsBodies(c));
        this.applySurface(body, c);
      } else if (this.tiltsBodies(c) && incoming >= -FIXED.supportSpeed){
        offerSupport(body, normal, true);
      }
      if (normal.y < -0.65 || this.tiltsBodies(c)) body.contactNormal = normal;
      this.onHit(c, body, info, speed, energy, allowImpact);
    }
    this.collideBlocks(body, allowImpact);
    this.collideTerrain(body, allowImpact);
  }

  tiltsBodies(c){ return c.type === 'arc'; }

  acceptHit(c, body, info){
    if (c.type === 'one_way'){
      const face = Number(c.e.params.solid_face)|0;
      const n = [v(0,-1),v(0,1),v(-1,0),v(1,0)][face];
      const r = oneWayRect(c);
      let onSolidSide, movingIn;
      if (Math.abs(n.y) > 0.5) onSolidSide = (body.pos.y-(r.y+r.h*0.5))*n.y > 0;
      else onSolidSide = (body.pos.x-(r.x+r.w*0.5))*n.x > 0;
      movingIn = vdot(body.vel,n) <= 0;
      return onSolidSide && movingIn;
    }
    if (c.type === 'breakable'){
      return !c.broken && (!!c.e.params.side_break || this.faceMatches(c, info.normal));
    }
    return true;
  }
  faceMatches(c, n){
    if (c.e.params.side_break && Math.abs(n.x) > 0.5) return true;
    const face = Number(c.e.params.face)|0;
    if (face === 1) return n.y > 0.5;
    if (face === 2) return n.x > 0.5;
    if (face === 3) return n.x < -0.5;
    if (face === 4) return true;
    return n.y < -0.5;
  }
  onImpact(c, body, info, speed, energy){
    if (c.type === 'breakable' && !c.broken){
      if (this.faceMatches(c, info.normal)){
        let need = Number(c.e.params.threshold ?? 320);
        if (c.e.params.side_break && Math.abs(info.normal.x) > 0.5){
          const st = Number(c.e.params.side_threshold ?? 0);
          need = st > 0 ? st : need*0.5;
        }
        if (energy >= need && speed > 90){
          this.breakComp(c, info.point, info.normal);
          body.vel = vadd(body.vel, vscale(info.normal, speed*0.17));
        } else if (energy > need*0.55){
          c.cracks = Math.min(c.cracks+1,4);
          c.hitFlash = 1;
        }
      }
    }
    if (c.type === 'impact_plate'){
      const mode = Number(c.e.params.trigger_mode)|0;
      if (mode === 0 && !(c.e.params.foot_only && body === this.rig.head))
        this.tryPlate(c, energy);
    }
  }
  onHit(c, body, info, speed, energy, allowImpact){
    switch (c.type){
      case 'sticky': {
        if (this.stick(body, body.pos, info.normal, c, Number(c.e.params.hold ?? 208))) c.flash = 1;
        break;
      }
      case 'trampoline': {
        if (!allowImpact) break;
        const minImpact = Number(c.e.params.min_impact ?? 110);
        if (speed < minImpact || c.clock-c.firedAt < Number(c.e.params.cooldown ?? 0.10)) break;
        c.firedAt = c.clock;
        const launch = clamp(speed*Number(c.e.params.bounce ?? 1.05),
          Number(c.e.params.min_launch ?? 620), Number(c.e.params.max_launch ?? 1500));
        body.vel = vadd(body.vel, vscale(info.normal, launch));
        c.squash = 1;
        break;
      }
      case 'goal': if (!c.lit && info.normal.y < -0.65) c.lit = true; break;
    }
  }

  breakComp(c, at=v(0,0), normal=v(0,-1)){
    if (c.broken) return;
    c.broken = true;
    c.respawnLeft = Number(c.e.params.respawn ?? 0);
    c.shatterT = 0;
    if (c.channel) this.fireChannel(c.channel, true);
    const group = String(c.e.params.group || '');
    if (group){
      for (const o of this.comps){
        if (o !== c && o.type === 'breakable' && String(o.e.params.group||'') === group && !o.broken){
          o.broken = true; o.respawnLeft = Number(o.e.params.respawn ?? 0); o.shatterT = 0;
        }
      }
    }
  }
  onBlockHit(c, block, info){
    if (c.type === 'breakable' && !c.broken){
      if (Number(info.energy) >= Number(c.e.params.threshold ?? 320))
        this.breakComp(c, info.point, info.normal);
    } else if (c.type === 'impact_plate'){
      if (Number(c.e.params.trigger_mode) === 0) this.tryPlate(c, Number(info.energy));
    } else if (c.type === 'trampoline'){
      if (Number(info.speed) < Number(c.e.params.min_impact ?? 110)) return;
      if (c.clock-c.firedAt < Number(c.e.params.cooldown ?? 0.10)) return;
      c.firedAt = c.clock;
      const launch = clamp(Number(info.speed)*Number(c.e.params.bounce ?? 1.05),
        Number(c.e.params.min_launch ?? 620), Number(c.e.params.max_launch ?? 1500));
      if (Math.abs(info.normal.y) > 0.5) block.vy = -launch*Math.sign(-info.normal.y);
      c.squash = 1;
    }
  }

  tryPlate(c, energy){
    const threshold = Number(c.e.params.threshold ?? 240);
    if (c.triggered || energy < threshold) return;
    c.triggered = true;
    c.releaseLeft = Number(c.e.params.hold_time ?? 2);
    if (c.channel) this.fireChannel(c.channel, true);
  }
  fireChannel(name, on){
    for (const o of this.comps){
      if (o.channel !== name || !o.active || o.retired) continue;
      if (o.type === 'breakable' && on && !o.broken) this.breakComp(o);
      if (o.type === 'conveyor' && (o.e.params.reverse_on_channel ?? true)) o.flipped = on;
      if (o.type === 'piston'){
        o.pistonPowered = on;
        if (on && Number(o.e.params.mode) === 1) o.pistonCycle = 0;
      }
    }
  }

  applySurface(body, c){
    const p = c.e.params || {};
    switch (c.type){
      case 'ice':
        body.traction = Number(p.traction ?? 0.15);
        body.brake = 0.02;
        body.speedScale = Number(p.speed_scale ?? 1.5);
        body.surface = 'ice';
        break;
      case 'conveyor': {
        const dir = [v(-1,0),v(1,0),v(0,-1),v(0,1)][Number(p.direction ?? 1)];
        const sp = Number(p.speed ?? 190);
        body.carried = v(dir.x*sp*(c.flipped?-1:1), dir.y*sp*(c.flipped?-1:1));
        body.surface = 'conveyor';
        break;
      }
      case 'trampoline': body.surface = 'trampoline'; break;
      case 'goal': body.surface = 'goal'; break;
      case 'one_way': body.surface = 'one-way'; break;
      case 'breakable': body.surface = 'breakable'; break;
      default: body.surface = '';
    }
  }

  collideBlocks(body, allowImpact){
    for (const b of this.blocks){
      if (!b.active) continue;
      const info = circleRect(body.pos, body.radius, {x:b.x,y:b.y,w:b.w,h:b.h}, 0);
      if (!info) continue;
      const normal = info.normal;
      const incoming = vdot(body.vel, normal);
      body.pos = vadd(body.pos, vscale(normal, info.penetration));
      if (incoming < 0){
        this.pushBlock(b, normal, -incoming, body.mass);
        if (Math.abs(normal.x) < 0.5) body.vel = vsub(body.vel, vscale(normal, incoming));
      }
      if (normal.y < -0.65){
        body.grounded = true;
        offerSupport(body, normal, false);
        body.contactNormal = normal;
        body.carried = vadd(body.carried, v(b.vx,b.vy));
        body.surface = 'block';
      }
    }
  }
  pushBlock(b, normal, speed, bodyMass){
    if (b.frozen || !b.active) return;
    const direction = vscale(normal,-1);
    let share = bodyMass/Math.max(b.mass,0.25)*b.pushScale;
    if (normal.y > 0.5) share *= 0.65;
    const target = Math.min(speed*share, speed);
    const along = vdot(v(b.vx,b.vy), direction);
    if (target > along){
      const add = target-along;
      b.vx += direction.x*add; b.vy += direction.y*add;
    }
  }

  collideTerrain(body, allowImpact){
    for (const s of this.terrain){
      if (s.gate >= 0 && s.gate < this.broken) continue;
      const info = circleRect(body.pos, body.radius, s.rect, 0);
      if (!info) continue;
      const normal = info.normal;
      if (allowImpact && normal.y < -0.55 && body.vel.y > 90){
        if (s.gate >= 0 && s.gate === this.broken){
          const energy = 0.5*body.mass*body.vel.y*body.vel.y/GRAV_ENERGY;
          if (energy >= this.gates[s.gate].need){
            this.gates[s.gate].broken = true;
            this.broken += 1;
            body.vel.y *= 0.83;
            continue;
          }
        }
      }
      if (allowImpact && body === this.rig.foot && normal.y < -0.65 && s.dock
          && (body.vel.y > 90 || this.finishOnDock) && this.broken === this.gates.length && !this.completed){
        this.completed = true;
      }
      body.pos = vadd(body.pos, vscale(normal, info.penetration));
      const incoming = vdot(body.vel, normal);
      if (incoming < 0){
        const bounce = (allowImpact && incoming < -220) ? 0.12 : 0;
        body.vel = vsub(body.vel, vscale(normal, incoming*(1+bounce)));
      }
      if (normal.y < -0.65){
        body.grounded = true;
        offerSupport(body, normal, false);
      }
    }
  }

  /* ── 物块 ── */
  blockSolids(exclude){
    const rects = [];
    for (const s of this.terrain){
      if (s.gate >= 0 && s.gate < this.broken) continue;
      rects.push(s.rect);
    }
    for (const c of this.comps){
      if (c === exclude || !c.active || c.retired || !this.blocksBodies(c)) continue;
      if (c.type === 'arc'){ rects.push(c.rect); continue; }
      rects.push(...compCollisionRects(c));
    }
    for (const b of this.blocks){
      if (b !== exclude && b.active) rects.push({x:b.x,y:b.y,w:b.w,h:b.h});
    }
    return rects;
  }
  surfaceBelow(block){
    const bottom = block.y+block.h;
    for (const c of this.comps){
      if (!c.active || c.retired || c.type === 'pushable') continue;
      if (c.type === 'arc'){
        if (Math.abs(c.rect.y+c.rect.h-bottom) <= 4 && block.x+block.w >= c.rect.x && block.x <= c.rect.x+c.rect.w)
          return {};
        continue;
      }
      for (const piece of compCollisionRects(c)){
        if (Math.abs(piece.y-bottom) > 4) continue;
        if (block.x+block.w < piece.x || block.x > piece.x+piece.w) continue;
        return this.surfaceOf(c);
      }
    }
    return {};
  }
  surfaceOf(c){
    const p = c.e.params || {};
    if (c.type === 'ice') return {name:'ice', friction:Number(p.block_friction ?? 0.02)};
    if (c.type === 'conveyor'){
      const dir = [v(-1,0),v(1,0),v(0,-1),v(0,1)][Number(p.direction ?? 1)];
      const sp = Number(p.speed ?? 190);
      return {name:'conveyor', friction:0.6, carried:v(dir.x*sp*(c.flipped?-1:1), dir.y*sp*(c.flipped?-1:1))};
    }
    return {name:c.type, friction:1};
  }
  tickBlocks(dt){
    for (const b of this.blocks){
      b.clock += dt;
      if (b.frozen || !b.active){ b.landedSpeed = 0; continue; }
      const below = this.surfaceBelow(b);
      b.vy += this.tuning.gravity*dt;
      const friction = b.friction*Number(below.friction ?? 1);
      if (b.grounded && friction > 0) b.vx = moveToward(b.vx, 0, friction*dt);
      if (below.carried){
        b.vx = moveToward(b.vx, below.carried.x, 900*dt);
        b.vy = moveToward(b.vy, below.carried.y, 900*dt);
      }
      b.vx = clamp(b.vx,-520,520);
      b.vy = clamp(b.vy,-1800,2200);
      const solids = this.blockSolids(b);
      const wasGrounded = b.grounded;
      b.grounded = false;
      b.landedSpeed = 0;
      const dx = b.vx*dt;
      if (dx !== 0){
        b.x += dx;
        for (const rect of solids){
          if (overlap(b,rect)){
            b.x = dx > 0 ? rect.x-b.w : rect.x+rect.w;
            b.vx = 0;
          }
        }
      }
      const dy = b.vy*dt;
      const fallSpeed = b.vy;
      if (dy !== 0){
        b.y += dy;
        for (const rect of solids){
          if (overlap(b,rect)){
            if (dy > 0){
              b.y = rect.y-b.h;
              b.grounded = true;
              b.landedSpeed = Math.max(fallSpeed, b.landedSpeed);
              b.landedAt = v(b.x+b.w*0.5, rect.y);
            } else b.y = rect.y+rect.h;
            b.vy = 0;
          }
        }
      }
      if (!b.grounded){
        const probe = {x:b.x,y:b.y+1,w:b.w,h:b.h};
        for (const rect of solids){
          if (overlap(probe,rect)){
            b.grounded = true;
            b.landedSpeed = Math.max(b.landedSpeed, Math.abs(b.vy));
            b.landedAt = v(b.x+b.w*0.5, rect.y);
            break;
          }
        }
      }
      if (b.landedSpeed > 0 && !wasGrounded && b.grounded) this.blockImpact(b);
    }
  }
  blockImpact(b){
    const energy = 0.5*b.mass*b.landedSpeed*b.landedSpeed/GRAV_ENERGY;
    if (energy < 20){ b.landedSpeed = 0; return; }
    const bottom = b.y+b.h;
    for (const c of this.comps){
      if (!c.active || c.retired || c.type === 'pushable') continue;
      const rects = c.type === 'arc' ? [c.rect] : compCollisionRects(c);
      let hitRect = null;
      for (const piece of rects){
        if (Math.abs(piece.y-bottom) > 6) continue;
        if (b.x+b.w < piece.x || b.x > piece.x+piece.w) continue;
        hitRect = piece; break;
      }
      if (!hitRect) continue;
      this.onBlockHit(c, b, {normal:v(0,-1), energy, speed:b.landedSpeed,
        point:b.landedAt, penetration:0, drop_cells:0, vel_before:v(b.vx,b.vy)});
      break;
    }
    b.landedSpeed = 0;
  }

  /* ── 组件 tick ── */
  tickComponents(dt){
    const t = this.tuning, rig = this.rig;
    for (const c of this.comps){
      c.clock += dt;
      const p = c.e.params || {};
      if (!c.active || c.retired){
        if (c.type === 'talk') c.near = false;
        continue;
      }
      if (c.type === 'damping'){
        const r = c.rect;
        let occ = 0;
        for (const body of [rig.head, rig.foot]){
          if (body.pos.x > r.x && body.pos.x < r.x+r.w && body.pos.y > r.y && body.pos.y < r.y+r.h){
            body.drag = Math.max(body.drag, Number(p.drag ?? 3.2));
            body.gscale = Number(p.gravity_scale ?? 0.45);
            const up = Number(p.updraft ?? 0);
            if (up > 0) body.vel.y -= up*dt*60;
            occ++;
          }
        }
        c.occupancy = occ;
        if (p.affects_blocks !== false){
          for (const b of this.blocks){
            if (rectsOverlap({x:b.x,y:b.y,w:b.w,h:b.h}, r)){
              const k = 1 + Number(p.drag ?? 3.2)*0.35*dt;
              b.vx /= k; b.vy /= k;
              b.vy += t.gravity*(Number(p.gravity_scale ?? 0.45)-1)*dt;
            }
          }
        }
      }
      if (c.type === 'breakable'){
        c.hitFlash = moveToward(c.hitFlash, 0, dt*4);
        if (c.broken){
          if (c.respawnLeft > 0){
            c.respawnLeft -= dt;
            if (c.respawnLeft <= 0){ c.broken = false; c.cracks = 0; c.shatterT = 0; }
          } else {
            c.shatterT += dt;
            if (c.shatterT >= Number(p.shatter_time ?? 0.45)) c.shattered = true;
          }
        }
      }
      if (c.type === 'impact_plate') this.tickPlate(c, dt);
      if (c.type === 'trampoline') c.squash = moveToward(c.squash, 0, dt*5);
      if (c.type === 'piston') this.tickPiston(c, dt);
      if (c.type === 'talk'){
        const inside = !this.dialogOpen
          && vdist(rig.foot.pos, compCenter(c)) <= Math.max(8, Number(p.radius_cells ?? 4)*CELL);
        if (inside !== c.near){ c.near = inside; }
      }
      if (c.type === 'goal'){
        // 视觉脉冲交给绘制层；这里只保留 lit 状态。
      }
    }
  }

  tickPiston(c, dt){
    if (!c.active) return;
    const p = c.e.params;
    c.pistonLastExtension = c.pistonExtension;
    const period = Math.max(Number(p.period ?? 2.4), 0.05);
    if (Number(p.mode) === 2){
      c.pistonCycle = moveToward(c.pistonCycle, c.pistonPowered ? 1 : 0, dt/period);
      c.pistonExtension = smoothStep(c.pistonCycle);
    } else {
      if (Number(p.mode) === 0) c.pistonCycle = ((c.pistonCycle + dt/period)%1+1)%1;
      else if (c.pistonPowered) c.pistonCycle = Math.min(1, c.pistonCycle+dt/period);
      const raw = 1-Math.abs(2*c.pistonCycle-1);
      const dwell = Number(p.dwell ?? 0.15);
      const k = clamp((raw-dwell*0.5)/Math.max(1-dwell,0.05), 0, 1);
      c.pistonExtension = smoothStep(k);
    }
    const speed = Math.abs(c.pistonExtension-c.pistonLastExtension)/Math.max(dt,1e-4)
      * (Number(p.stroke)||12)*CELL;
    this.pistonShove(c, speed);
  }
  pistonShove(c, speed){
    const rects = compCollisionRects(c);
    const strength = Math.min(Number(c.e.params.power ?? 420)*0.35 + speed*0.08, 520);
    const dir = pistonAxisDir(c);
    for (const body of [this.rig.head, this.rig.foot]){
      if (isStuck(body)) continue;
      let info = null;
      for (const rect of rects){
        const hit = circleRect(body.pos, body.radius, rect, 0);
        if (hit && (!info || hit.penetration > info.penetration)) info = hit;
      }
      if (!info) continue;
      body.pos = vadd(body.pos, vscale(info.normal, info.penetration));
      const inward = vdot(body.vel, info.normal);
      if (inward < 0) body.vel = vsub(body.vel, vscale(info.normal, inward));
      body.vel = vadd(body.vel, vscale(info.normal, strength*0.05));
      if (c.pistonExtension > c.pistonLastExtension)
        body.vel = vadd(body.vel, vscale(dir, Math.min(strength*0.05,26)));
    }
    for (const b of this.blocks){
      const mine = {x:b.x,y:b.y,w:b.w,h:b.h};
      let touched = false;
      for (const rect of rects) if (rectsOverlap(mine,rect)){ touched = true; break; }
      if (!touched) continue;
      const push = vscale(dir, Math.max(strength*0.04,6));
      b.vx += push.x; b.vy += push.y;
      b.x += push.x*0.02; b.y += push.y*0.02;
    }
  }

  tickPlate(c, dt){
    const p = c.e.params;
    c.pressed = moveToward(c.pressed, 0, dt*2.5);
    c.flash = moveToward(c.flash, 0, dt*3);
    const mode = Number(p.trigger_mode ?? 0);
    if (mode === 1 && c.active && this.weightPressed(c)){
      if (!c.triggered){
        c.triggered = true;
        if (c.channel) this.fireChannel(c.channel, true);
      }
      c.pressed = 1;
      c.releaseLeft = Number(p.hold_time ?? 2);
      return;
    }
    if (!c.triggered) return;
    if (p.latching !== false){
      if (mode === 1 && c.pressed <= 0){
        c.triggered = false;
        if (c.channel) this.fireChannel(c.channel, false);
      }
    } else {
      c.releaseLeft -= dt;
      if (c.releaseLeft <= 0){
        c.triggered = false;
        if (c.channel) this.fireChannel(c.channel, false);
      }
    }
  }
  weightPressed(c){
    const r = c.rect;
    const bodies = [this.rig.foot];
    if (!c.e.params.foot_only) bodies.push(this.rig.head);
    for (const body of bodies){
      const bottom = body.pos.y + body.radius;
      if (Math.abs(bottom-r.y) > 4) continue;
      if (body.pos.x-body.radius >= r.x+r.w || body.pos.x+body.radius <= r.x) continue;
      return true;
    }
    for (const b of this.blocks){
      if (!b.active || b.frozen) continue;
      if (Math.abs(b.y+b.h-r.y) > 6) continue;
      if (b.x+b.w <= r.x || b.x >= r.x+r.w) continue;
      return true;
    }
    return false;
  }

  /* ── 对话 ── */
  refreshTalkTarget(){
    this.talkTarget = null;
    if (this.dialogOpen || !this.rig) return;
    let best = Infinity;
    for (const c of this.comps){
      if (c.type !== 'talk' || !c.active || c.retired) continue;
      if (c.e.params.one_shot && c.talked) continue;
      const d = vdist(this.rig.foot.pos, compCenter(c));
      if (d <= Math.max(8, Number(c.e.params.radius_cells ?? 4)*CELL) && d < best){
        best = d; this.talkTarget = c;
      }
    }
  }
  openDialog(c){
    if (!c || c.type !== 'talk') return;
    const lines = String(c.e.params.text || '').split('\n');
    while (lines.length && lines[lines.length-1].trim() === '') lines.pop();
    if (!lines.length) return;
    this.dialogSpeaker = String(c.e.params.speaker || '旁白');
    this.dialogLines = lines;
    this.dialogIndex = 0;
    this.dialogOpen = true;
    this.talkTarget = null;
    if (c.e.params.one_shot) c.talked = true;
  }
  advanceDialog(){
    if (!this.dialogOpen) return;
    if (this.dialogIndex+1 >= this.dialogLines.length){ this.closeDialog(); return; }
    this.dialogIndex += 1;
  }
  closeDialog(){
    this.dialogOpen = false;
    this.dialogLines = [];
    this.dialogIndex = 0;
    this.dialogSpeaker = '';
  }

  roomAt(x, y){
    const C = this.tuning.cell;
    const offs = roomOffsets();
    for (let i = 0; i < proj.rooms.length; i++){
      const y0 = offs[i]*C, y1 = y0 + proj.rooms[i].rows*C;
      if (x >= 0 && x < proj.rooms[i].cols*C && y >= y0 && y < y1) return i;
    }
    return -1;
  }
}

function overlap(b, rect){ return b.x < rect.x+rect.w && b.x+b.w > rect.x && b.y < rect.y+rect.h && b.y+b.h > rect.y; }
function rectsOverlap(a,b){ return a.x < b.x+b.w && a.x+a.w > b.x && a.y < b.y+b.h && a.y+a.h > b.y; }
function compCenter(c){ return v(c.rect.x+c.rect.w*0.5, c.rect.y+c.rect.h*0.5); }
