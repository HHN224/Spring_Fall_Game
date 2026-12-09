"use strict";
/* ============================================================================
   COILFALL · 关卡工作台 v2
   ----------------------------------------------------------------------------
   这一版对齐的是 2026-12 的 main 分支（rig v3 + 细网格）：

   · 16 px 网格：level.gd / room.gd / solid_thing.gd / map_component.gd 全部
     硬编码 CELL = 16，所以这里不再提供「改网格宽度」——改了导出的场景也对不上。
   · 双圆身体：头 r=13、脚 r=16，质量 1 / 1.35；弹簧 66 / 30 / 230。
   · 收缩杆：起跳后等弹簧伸展再锁杆，自动收到 76 px；空中 C 收杆。
   · 上下半身分离（F）：绳子、短按切换控制、长按收回、隔墙保护。
   · 小跳（Space）：当前正常跳高的一半。
   · 曲面支撑：圆弧轨道（1/4 弧 + 半圆）用姿态弹簧贴合法线，切线操控。
   · 对话点（E）：打开时冻结物理。
   · 16 个积木：13 个旧组件 + 圆弧轨道 + 对话点 + 地形。

   物理是 rig/coil_rig.gd、collision/*.gd、components/*.gd 的逐行 JS 移植，
   设计目标是「网页里试玩的弹道 = Godot 里的弹道」。固定 240 Hz 步进。
   ========================================================================== */

const CELL = 16;
const GRAV_ENERGY = 1000.0;
const SAVE_KEY = 'coilfall_level_editor_v2';
const FIXED = {
  cell: 16,
  headRadius: 13.0,
  footRadius: 16.0,
  headMass: 1.0,
  footMass: 1.35,
  standHeight: 84.0,
  crouchHeight: 59.0,
  restPreload: 11.0,
  restLength: 66.0,
  minLength: 30.0,
  maxLength: 230.0,
  restStiffness: 95.0,
  launchImpulse: 1160.0,
  chargeRate: 2.8,
  walkSpeed: 220.0,
  groundAccel: 650.0,
  groundBrake: 2600.0,
  supportSpeed: 200.0,
  groundHorizontal: 396.0,
  airHorizontal: 1400.0,
  curvedFriction: 120.0,
  rodSettle: 76.0,
  rodRetract: 32.0,
  rodMin: 44.0,
  rodMax: 120.0,
  rodSettleSpeed: 640.0,
  rodContractSpeed: 900.0,
  jumpAnchorHeight: 128.8,
  jumpAnchorRod: 76.0,
  jumpPerRod: 0.4,
  smallJumpLift: 0.919,
  splitImpulse: 420.0,
  reelSpeed: 560.0,
  reelTimeout: 2.6,
  fHoldTime: 0.35,
};

/* ── 调参 schema（预览用；运行时的真正来源见 note） ─────────────────────── */
const TUNING = [
  {k:'headRadius',    label:'头半径',      min:6,   max:40,  step:0.5, def:13,   unit:'px', group:'角色尺寸', note:'player.tscn → Player → 角色尺寸 → head_radius'},
  {k:'footRadius',    label:'脚半径',      min:6,   max:40,  step:0.5, def:16,   unit:'px', group:'角色尺寸', note:'player.tscn → foot_radius'},
  {k:'standHeight',   label:'站立总高',    min:40,  max:160, step:0.5, def:84,   unit:'px', group:'角色尺寸', note:'player.tscn → stand_height（实际生效的是场景里 Head/Foot 的距离）'},
  {k:'crouchHeight',  label:'蹲下总高',    min:20,  max:120, step:0.5, def:59,   unit:'px', group:'角色尺寸', note:'player.tscn → crouch_height'},
  {k:'jumpHeight',    label:'满蓄跳高',    min:60,  max:200, step:0.1, def:128.8,unit:'px', group:'跳跃与分体', note:'player.tscn → jump_height；和杆长双向联动'},
  {k:'jumpPower',     label:'额外力度',    min:0.5, max:2.0, step:0.05,def:1.0,  unit:'×',  group:'跳跃与分体', note:'player.tscn → jump_power（会同时影响砸地）'},
  {k:'rodRetract',    label:'C 收杆长度',  min:20,  max:90,  step:1,   def:32,   unit:'px', group:'跳跃与分体', note:'player.tscn → rod_retract_length'},
  {k:'splitImpulse',  label:'分离冲量',    min:80,  max:1200,step:10,  def:420,  unit:'px/s',group:'跳跃与分体', note:'player.tscn → split_impulse'},
  {k:'gravity',       label:'重力',        min:200, max:3000,step:10,  def:1050, unit:'px/s²',group:'弹簧与重力', note:'rig/coil_rig.gd → GRAVITY'},
  {k:'restStiffness', label:'弹簧刚度',    min:20,  max:300, step:1,   def:95,   unit:'',   group:'弹簧与重力', note:'rig/coil_rig.gd → REST_STIFFNESS'},
  {k:'launchImpulse', label:'释放冲量',    min:300, max:3000,step:10,  def:1160, unit:'',   group:'弹簧与重力', note:'player_view.gd → BASE_LAUNCH_IMPULSE（再乘 jump_power）'},
  {k:'chargeRate',    label:'蓄力速率',    min:0.5, max:8,   step:0.1, def:2.8,  unit:'/s', group:'弹簧与重力', note:'rig.step() 里写死的 2.8；改它需要改脚本'},
  {k:'walkSpeed',     label:'步行速度',    min:60,  max:600, step:5,   def:220,  unit:'px/s',group:'移动', note:'rig/coil_rig.gd → WALK_SPEED'},
  {k:'groundAccel',   label:'地面加速',    min:100, max:2000,step:10,  def:650,  unit:'px/s²',group:'移动', note:'rig/coil_rig.gd → 650'},
  {k:'groundBrake',   label:'地面制动',    min:200, max:6000,step:50,  def:2600, unit:'px/s²',group:'移动', note:'rig/coil_rig.gd → 2600'},
];

/* ── 积木 schema ─────────────────────────────────────────────────────────── */
/* thin: 地形薄板 24 px（solid_thing.gd 的 thin）
   strip: 组件薄条厚度（冰/传送带 16、蹦床 18、目标台 12）
   fixed: 占格由自己的参数推出来（圆弧轨道的半径模式）
   marker: 不参与物理的标记（对话点） */
const KINDS = {
  platform:   {name:'实体平台', group:'terrain', sw:'#263f4d', desc:'地板', kind:0, defCells:[4,1]},
  shelf:      {name:'薄棚架',   group:'terrain', sw:'#2f4a58', desc:'能穿过的板', kind:1, thin:true, defCells:[4,1]},
  wall:       {name:'井壁',     group:'terrain', sw:'#1b2f3a', desc:'墙', kind:2, defCells:[1,4]},
  gate:       {name:'裂纹闸门', group:'terrain', sw:'#694338', desc:'砸碎落下去', thin:true, defCells:[4,1],
               params:[{k:'break_energy',label:'破板能量',min:0,max:5000,step:10,def:250},
                       {k:'title',label:'闸门名',type:'text',def:'闸门'},
                       {k:'hint',label:'提示',type:'textarea',def:''}]},
  dock:       {name:'回收站',   group:'terrain', sw:'#1d4a3d', desc:'终点', thin:true, defCells:[3,1]},
  spawn:      {name:'出生点',   group:'terrain', sw:'#7ef2ce', desc:'脚落地的那一格', single:true},
  solid_block:{name:'实体方块', group:'comp', sw:'#2b4655', desc:'弹簧也挡', scene:'components/实体平台/solid_block.tscn', defCells:[2,2]},
  membrane:   {name:'半透膜',   group:'comp', sw:'#8ff5d6', desc:'挡身体放弹簧', scene:'components/半透膜/membrane.tscn', defCells:[1,4],
               params:[{k:'pulse_speed',label:'呼吸速度',min:0,max:8,step:0.1,def:2.0}]},
  sticky:     {name:'粘性平台', group:'comp', sw:'#6b4a2c', desc:'把身体粘住', scene:'components/粘性平台/sticky_platform.tscn', defCells:[3,1],
               params:[{k:'hold',label:'撕开长度',min:40,max:240,step:1,def:208},
                       {k:'peel_time',label:'揭膜时间',min:0.02,max:0.5,step:0.01,def:0.10}]},
  trampoline: {name:'蹦床',     group:'comp', sw:'#13232e', desc:'弹射', strip:18, scene:'components/蹦床/trampoline.tscn', defCells:[2,1],
               params:[{k:'bounce',label:'弹性',min:0,max:2,step:0.05,def:1.05},
                       {k:'min_launch',label:'最低弹速',min:0,max:2000,step:10,def:620},
                       {k:'max_launch',label:'最高弹速',min:100,max:3000,step:10,def:1500},
                       {k:'min_impact',label:'最小冲击',min:0,max:400,step:5,def:110},
                       {k:'cooldown',label:'冷却',min:0,max:0.5,step:0.01,def:0.10}]},
  one_way:    {name:'单向平台', group:'comp', sw:'#1d3440', desc:'单面碰撞', scene:'components/单向平台/one_way_platform.tscn', defCells:[3,1],
               params:[{k:'solid_face',label:'实体面',type:'enum',opts:['顶','底','左','右'],def:0}]},
  breakable:  {name:'可破碎板', group:'comp', sw:'#5c3a2e', desc:'冲击碎裂', scene:'components/可破碎平台/breakable_platform.tscn', defCells:[2,1],
               params:[{k:'threshold',label:'破碎能量',min:0,max:5000,step:10,def:320},
                       {k:'face',label:'受力面',type:'enum',opts:['顶','底','左','右','任意'],def:0},
                       {k:'side_break',label:'侧面也碎',type:'bool',def:false},
                       {k:'side_threshold',label:'侧面能量',min:0,max:5000,step:10,def:0},
                       {k:'respawn',label:'重生秒数',min:0,max:30,step:0.5,def:0},
                       {k:'group',label:'同碎组',type:'text',def:''},
                       {k:'shatter_time',label:'碎裂动画',min:0,max:2,step:0.05,def:0.45}]},
  impact_plate:{name:'冲击压力板',group:'comp',sw:'#14252f', desc:'触发通道', scene:'components/冲击压力板/impact_plate.tscn', defCells:[2,1],
               params:[{k:'trigger_mode',label:'触发方式',type:'enum',opts:['冲击','重量'],def:0},
                       {k:'threshold',label:'触发能量',min:0,max:4000,step:10,def:240},
                       {k:'latching',label:'触发后保持',type:'bool',def:true},
                       {k:'hold_time',label:'保持秒数',min:0.05,max:10,step:0.05,def:2.0},
                       {k:'foot_only',label:'只认脚',type:'bool',def:false}]},
  pushable:   {name:'可移动物块',group:'comp', sw:'#b08254', desc:'可以推的箱子', scene:'components/可移动物块/pushable_block.tscn', defCells:[1,1],
               params:[{k:'mass',label:'质量',min:0.25,max:5,step:0.05,def:1.0},
                       {k:'friction',label:'摩擦',min:0,max:3000,step:20,def:1400},
                       {k:'push_scale',label:'推动比',min:0,max:1.5,step:0.05,def:0.85},
                       {k:'frozen',label:'冻结',type:'bool',def:false}]},
  ice:        {name:'冰面',     group:'comp', sw:'#8fd7ff', desc:'打滑', strip:16, scene:'components/冰面/ice_floor.tscn', defCells:[3,1],
               params:[{k:'traction',label:'抓地',min:0,max:1,step:0.01,def:0.15},
                       {k:'speed_scale',label:'速度倍率',min:0.5,max:2.5,step:0.01,def:1.5},
                       {k:'block_friction',label:'箱子摩擦',min:0,max:1,step:0.01,def:0.02}]},
  conveyor:   {name:'传送带',   group:'comp', sw:'#101c24', desc:'运送', strip:16, scene:'components/传送带/conveyor.tscn', defCells:[4,1],
               params:[{k:'direction',label:'方向',type:'enum',opts:['左','右','上','下'],def:1},
                       {k:'speed',label:'速度',min:0,max:600,step:10,def:190},
                       {k:'reverse_on_channel',label:'通道反转',type:'bool',def:true}]},
  damping:    {name:'缓冲介质', group:'comp', sw:'#3f6f88', desc:'水里减速', scene:'components/缓冲介质/damping_medium.tscn', defCells:[4,3],
               params:[{k:'drag',label:'阻力',min:0,max:12,step:0.1,def:3.2},
                       {k:'gravity_scale',label:'重力倍率',min:-1,max:2,step:0.05,def:0.45},
                       {k:'affects_blocks',label:'影响箱子',type:'bool',def:true},
                       {k:'updraft',label:'上升气流',min:0,max:600,step:10,def:0}]},
  piston:     {name:'活塞',     group:'comp', sw:'#3d5a68', desc:'推挤', scene:'components/活塞/piston.tscn', defCells:[2,2],
               params:[{k:'axis',label:'伸出方向',type:'enum',opts:['上','下','左','右'],def:0},
                       {k:'stroke',label:'行程(格)',min:1,max:32,step:1,def:12},
                       {k:'period',label:'周期(秒)',min:0.4,max:8,step:0.1,def:2.4},
                       {k:'phase',label:'相位',min:0,max:1,step:0.05,def:0},
                       {k:'mode',label:'模式',type:'enum',opts:['循环','触发','保持'],def:0},
                       {k:'power',label:'推力',min:0,max:1200,step:10,def:420},
                       {k:'dwell',label:'端点停顿',min:0,max:0.8,step:0.05,def:0.15}]},
  goal:       {name:'目标台',   group:'comp', sw:'#1d4a3d', desc:'到达即点亮', strip:12, scene:'components/目标台/goal_pad.tscn', defCells:[2,1],
               params:[{k:'caption',label:'台名',type:'text',def:'目标'}]},
  arc:        {name:'圆弧轨道', group:'comp', sw:'#2b4655', desc:'1/4 弧 / 半圆', fixed:true, scene:'components/圆弧轨道/arc_track.tscn', defCells:[4,4],
               params:[{k:'shape',label:'形状',type:'enum',opts:['四分之一','半圆'],def:0},
                       {k:'orientation',label:'弧心角',type:'enum',opts:['左上','右上','左下','右下'],def:0},
                       {k:'mode',label:'凹凸',type:'enum',opts:['凸面(圆角实体)','凹面(弯壁)'],def:1},
                       {k:'radius_cells',label:'半径(格)',min:1,max:32,step:1,def:4}]},
  talk:       {name:'对话点',   group:'comp', sw:'#1f4450', desc:'E 对话', marker:true, scene:'components/对话点/talk_point.tscn', defCells:[4,2],
               params:[{k:'speaker',label:'说话人',type:'text',def:'旁白'},
                       {k:'text',label:'对话内容',type:'textarea',def:'……\n按 E 继续。'},
                       {k:'radius_cells',label:'交互半径(格)',min:1,max:16,step:0.5,def:4},
                       {k:'one_shot',label:'只读一次',type:'bool',def:false}]},
};

/* 地形薄板厚度（solid_thing.gd：thin = 24 px 顶条） */
const TERRAIN_STRIP = {shelf:24, gate:24, dock:24};
/* 有激活通道的组件（压力板广播；其余响应） */
const CHANNEL_KINDS = new Set(['breakable','impact_plate','conveyor','piston','membrane']);

const DEFAULT_PARAMS = {};
for (const [id, def] of Object.entries(KINDS)) {
  const p = {};
  if (def.params) for (const pd of def.params) p[pd.k] = pd.def;
  if (def.kind !== undefined) p.kind = def.kind;
  DEFAULT_PARAMS[id] = p;
}

/* ── 小工具 ──────────────────────────────────────────────────────────────── */
const clamp = (v,a,b)=>Math.max(a,Math.min(b,v));
const lerp = (a,b,t)=>a+(b-a)*t;
const smoothStep = t=>t*t*(3-2*t);
const v = (x,y)=>({x,y});
const vlen = a=>Math.hypot(a.x,a.y);
const vdot = (a,b)=>a.x*b.x+a.y*b.y;
const vadd = (a,b)=>v(a.x+b.x,a.y+b.y);
const vsub = (a,b)=>v(a.x-b.x,a.y-b.y);
const vscale = (a,k)=>v(a.x*k,a.y*k);
const vnorm = a=>{const l=vlen(a); return l>1e-9?v(a.x/l,a.y/l):v(0,0);};
const vrot = (a,r)=>v(a.x*Math.cos(r)-a.y*Math.sin(r), a.x*Math.sin(r)+a.y*Math.cos(r));
const vclamp = (a,lo,hi)=>v(clamp(a.x,lo.x,hi.x), clamp(a.y,lo.y,hi.y));
const vdist = (a,b)=>Math.hypot(a.x-b.x,a.y-b.y);
function moveToward(value, target, delta){
  if (Math.abs(target-value) <= delta) return target;
  return value + Math.sign(target-value)*delta;
}
const escapeHtml = value => String(value).replace(/[&<>"']/g, ch =>
  ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'})[ch]);
function hexA(hex, alpha){
  const n = parseInt(hex.slice(1),16);
  return `rgba(${(n>>16)&255},${(n>>8)&255},${n&255},${alpha})`;
}

/* 16 px 是项目常量；保留 T() 让「一格 = 多少像素」只有一个来源。 */
function T(){ return CELL; }

/* ── 项目状态 ─────────────────────────────────────────────────────────────── */
function defaultTuning(){
  const t = {};
  for (const s of TUNING) t[s.k] = s.def;
  return t;
}
function syncArcCells(e){
  const p = e.params;
  const r = clamp(Math.round(Number(p.radius_cells) || 4), 1, 32);
  p.radius_cells = r;
  if (Number(p.shape) === 1){ e.cw = r*2; e.ch = r; }
  else { e.cw = r; e.ch = r; }
}
function newRoom(name, withFloor=true){
  const r = {title:name, hint:'', cols:48, rows:28, cameraMode:2, entities:[]};
  if (withFloor){
    r.entities.push({type:'platform', cx:0, cy:r.rows-1, cw:r.cols, ch:1, params:{kind:0}});
    r.entities.push({type:'spawn', cx:3, cy:r.rows-1, cw:1, ch:1, params:{}});
  }
  return r;
}
function newProject(){
  const r = newRoom('校准层', false);
  r.entities.push(
    {type:'platform', cx:0,  cy:27, cw:18, ch:1, params:{kind:0}},
    {type:'gate',     cx:18, cy:27, cw:4,  ch:1, params:{break_energy:250, title:'第一道闸', hint:'蓄力砸穿它，掉进下一层'}},
    {type:'platform', cx:22, cy:27, cw:26, ch:1, params:{kind:0}},
    {type:'spawn',    cx:3,  cy:27, cw:1,  ch:1, params:{}},
    {type:'dock',     cx:44, cy:27, cw:3,  ch:1, params:{}},
    {type:'conveyor', cx:28, cy:27, cw:5,  ch:1, params:{direction:1, speed:190, reverse_on_channel:true}},
    {type:'talk',     cx:4,  cy:25, cw:4,  ch:2, params:{speaker:'老技师', text:'这口井最近不太稳。\n按 S 蓄力，松手就能把自己弹出去。\n按 E 继续。', radius_cells:4, one_shot:false}},
  );
  return {v:2, tuning:defaultTuning(), rooms:[r]};
}

let proj = null;
let activeRoom = 0;
let brush = null;
let selected = null;
let playing = false;

function readTuning(data, fallback = defaultTuning()){
  const tuning = {};
  for (const s of TUNING){
    const number = Number(data?.[s.k] ?? fallback[s.k]);
    const value = Number.isFinite(number) ? number : s.def;
    tuning[s.k] = clamp(s.k === 'cellSize' ? Math.round(value) : value, s.min, s.max);
  }
  // 蹲下高度至少要放得下两个半径，否则 minLength 会小于两球相切距离。
  tuning.crouchHeight = Math.max(tuning.crouchHeight, tuning.headRadius + tuning.footRadius + 1);
  return tuning;
}

function readProject(data){
  if (!Array.isArray(data?.rooms) || !data.rooms.length) throw new Error('存档至少需要一个房间');
  return {
    v:2,
    tuning:readTuning(data.tuning),
    rooms:data.rooms.map((room, index) => {
      if (!Array.isArray(room?.entities)) throw new Error(`房间 ${index+1} 缺少积木列表`);
      const cols = clamp(Math.round(Number(room.cols) || 48), 8, 160);
      const rows = clamp(Math.round(Number(room.rows) || 28), 6, 120);
      const entities = room.entities.map(entity => {
        if (!Object.hasOwn(KINDS, entity?.type)) throw new Error(`未知积木：${entity?.type}`);
        const {type} = entity;
        const def = KINDS[type];
        const cx = clamp(Math.round(Number(entity.cx) || 0), 0, cols - 1);
        const cy = clamp(Math.round(Number(entity.cy) || 0), 0, rows - 1);
        const cw = def.single ? 1 : clamp(Math.round(Number(entity.cw) || 1), 1, cols - cx);
        const ch = (def.single || def.thin || def.strip) ? 1 : clamp(Math.round(Number(entity.ch) || 1), 1, rows - cy);
        const params = {...DEFAULT_PARAMS[type]};
        for (const param of def.params || []){
          const value = entity.params?.[param.k];
          if (param.type === 'textarea' || param.type === 'text'){ if (typeof value === 'string') params[param.k] = value; }
          else if (param.type === 'bool'){ if (typeof value === 'boolean') params[param.k] = value; }
          else if (param.type === 'enum'){ if (Number.isInteger(Number(value))) params[param.k] = clamp(Number(value), 0, param.opts.length-1); }
          else if (!param.type && Number.isFinite(Number(value))) params[param.k] = clamp(Number(value), param.min, param.max);
        }
        if (def.kind !== undefined) params.kind = def.kind;
        if (typeof entity.params?.channel === 'string') params.channel = entity.params.channel;
        if (typeof entity.params?.active === 'boolean') params.active = entity.params.active;
        const e = {type, cx, cy, cw, ch, params};
        if (type === 'arc') syncArcCells(e);
        return e;
      });
      const spawn = entities.find(entity => entity.type === 'spawn');
      return {title:String(room.title || `房间${index+1}`), hint:String(room.hint || ''),
        cols, rows, cameraMode:clamp(Math.round(Number(room.cameraMode ?? 2) || 0), 0, 3),
        entities:entities.filter(entity => entity.type !== 'spawn' || entity === spawn)};
    }),
  };
}

try {
  const saved = localStorage.getItem(SAVE_KEY);
  if (saved) proj = readProject(JSON.parse(saved));
} catch (e) { console.warn('本地存档读取失败，使用默认关卡：', e); }
if (!proj || !proj.rooms || !proj.rooms.length) proj = newProject();

let saveTimer = null;
function autosave(){
  clearTimeout(saveTimer);
  const state = document.getElementById('saveState');
  if (state) state.textContent = '…';
  saveTimer = setTimeout(()=>{
    try {
      localStorage.setItem(SAVE_KEY, JSON.stringify(proj));
      if (state) state.textContent = '已自动保存';
    } catch {
      if (state) state.textContent = '本地保存不可用，可导出存档';
    }
  }, 350);
}

/* ── 房间纵向偏移（网页里把房间竖着叠起来） ─────────────────────────────── */
function roomOffsets(){
  const offs = [];
  let y = 0;
  for (const r of proj.rooms){ offs.push(y); y += r.rows + 2; }
  return offs;
}
function roomY0(i){ return roomOffsets()[i]; }

/* ── 实体几何（世界像素；网页世界坐标 = 每间房自己的格子 + 纵向偏移） ───── */
function entityRect(e, roomIdx){
  const def = KINDS[e.type];
  let x = e.cx*CELL, y = (roomY0(roomIdx) + e.cy)*CELL;
  let w = e.cw*CELL, h = e.ch*CELL;
  if (def.strip) h = def.strip;
  else if (def.thin) h = TERRAIN_STRIP[e.type] || 24;
  return {x, y, w, h};
}
function entityWorldCenter(e, roomIdx){
  const r = entityRect(e, roomIdx);
  return v(r.x + r.w*0.5, r.y + r.h*0.5);
}

/* 导出时给节点起名用的英文前缀 */
const TYPE_PREFIX = {
  platform:'Platform', shelf:'Shelf', wall:'Wall', gate:'Gate', dock:'Dock', spawn:'Spawn',
  solid_block:'SolidBlock', membrane:'Membrane', sticky:'StickyPanel', trampoline:'Trampoline',
  one_way:'OneWayPlatform', breakable:'Breakable', impact_plate:'ImpactPlate', pushable:'Crate',
  ice:'IceFloor', conveyor:'Conveyor', damping:'DampingMedium', piston:'Piston', goal:'GoalPad',
  arc:'ArcTrack', talk:'TalkPoint',
};
