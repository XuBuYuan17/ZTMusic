<script lang="ts">
  import type { SVGAttributes } from 'svelte/elements'

  type IconPathEl = { type: 'path'; d: string; fill?: string; stroke?: string; strokeWidth?: number; strokeLinecap?: 'inherit' | 'round' | 'butt' | 'square'; strokeLinejoin?: 'inherit' | 'round' | 'arcs' | 'miter-clip' | 'miter' | 'bevel'; opacity?: number }
  type IconCircleEl = { type: 'circle'; cx: number; cy: number; r: number; fill?: string; stroke?: string; strokeWidth?: number; opacity?: number }
  type IconLineEl = { type: 'line'; x1: number; y1: number; x2: number; y2: number }
  type IconPolygonEl = { type: 'polygon'; points: string; fill?: string; stroke?: string; strokeWidth?: number; opacity?: number }
  type IconPolylineEl = { type: 'polyline'; points: string }
  type IconTextEl = { type: 'text'; x: number; y: number; 'text-anchor'?: string; fontSize?: number; fontWeight?: string; content?: string }
  type IconElement = IconPathEl | IconCircleEl | IconLineEl | IconPolygonEl | IconPolylineEl | IconTextEl
  type IconExtraEl = { t: 'path'; d: string; f?: string }
  type IconShorthand = { v?: string; d: string; s?: boolean; strokeWidth?: number; extra?: IconExtraEl[] }
  type IconValue = string | IconElement[] | IconShorthand

  let { name = '', size = 22, strokeWidth = 2, class: className = '', fill = 'currentColor', ...rest }: {
    name?: string
    size?: number
    strokeWidth?: number
    class?: string
    fill?: string
  } & SVGAttributes<SVGSVGElement> = $props()

  const ICONS: Record<string, IconValue> = {
    radar: [{type:'circle',cx:12,cy:12,r:9,fill:'none',stroke:'currentColor',strokeWidth:1.8},{type:'circle',cx:12,cy:12,r:5,fill:'none',stroke:'currentColor',strokeWidth:1.8},{type:'path',d:'M12 12 18.4 5.6',fill:'none',stroke:'currentColor',strokeWidth:1.8,strokeLinecap:'round'},{type:'circle',cx:8,cy:15,r:1.5}],
    // navigation —— 统一 lucide 描边几何（线宽一致，不再混填充/半透明）
    home: [{type:'path',d:'M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8'},{type:'path',d:'M3 10a2 2 0 0 1 .709-1.528l7-5.999a2 2 0 0 1 2.582 0l7 5.999A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z'}],
    library: [{type:'path',d:'m16 6 4 14'},{type:'path',d:'M12 6v14'},{type:'path',d:'M8 8v12'},{type:'path',d:'M4 4v16'}],
    history: [{type:'path',d:'M3 12a9 9 0 1 0 9-9 9.75 9.75 0 0 0-6.74 2.74L3 8'},{type:'path',d:'M3 3v5h5'},{type:'path',d:'M12 7v5l4 2'}],
    grid: [{type:'path',d:'M3 3h7v7H3z'},{type:'path',d:'M14 3h7v7h-7z'},{type:'path',d:'M14 14h7v7h-7z'},{type:'path',d:'M3 14h7v7H3z'}],
    explore: [{type:'circle',cx:12,cy:12,r:10},{type:'path',d:'m16.24 7.76-1.804 5.411a2 2 0 0 1-1.265 1.265L7.76 16.24l1.804-5.411a2 2 0 0 1 1.265-1.265z'}],
    compass: [{type:'circle',cx:12,cy:12,r:10},{type:'path',d:'m16.24 7.76-1.804 5.411a2 2 0 0 1-1.265 1.265L7.76 16.24l1.804-5.411a2 2 0 0 1 1.265-1.265z'}],
    // sidebar
    calendar: 'M3 4h18v18H3zm13-2v4M8 2v4M3 10h18',
    liked: 'M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z',
    clock: [{type:'circle',cx:12,cy:12,r:10},{type:'polyline',points:'12 6 12 12 16 14'}],
    daily: 'M3 4h18v18H3zm13-2v4M8 2v4M3 10h18',
    messages: [{type:'path',d:'M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z'}],
    // 音源标识：B 站小电视
    bilibili: [{type:'path',d:'M7 2.5 9.6 6'},{type:'path',d:'M17 2.5 14.4 6'},{type:'path',d:'M4.5 6h15A2.5 2.5 0 0 1 22 8.5v8A2.5 2.5 0 0 1 19.5 19h-15A2.5 2.5 0 0 1 2 16.5v-8A2.5 2.5 0 0 1 4.5 6z'},{type:'path',d:'M9.4 11.2v2.6'},{type:'path',d:'M14.6 11.2v2.6'}],
    moon: [{type:'path',d:'M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9z'}],
    sun: [{type:'circle',cx:12,cy:12,r:4},{type:'path',d:'M12 2v2'},{type:'path',d:'M12 20v2'},{type:'path',d:'m4.93 4.93 1.41 1.41'},{type:'path',d:'m17.66 17.66 1.41 1.41'},{type:'path',d:'M2 12h2'},{type:'path',d:'M20 12h2'},{type:'path',d:'m6.34 17.66-1.41 1.41'},{type:'path',d:'m19.07 4.93-1.41 1.41'}],
    settings: [{type:'path',d:'M20 7h-9'},{type:'path',d:'M14 17H5'},{type:'circle',cx:17,cy:17,r:3},{type:'circle',cx:7,cy:7,r:3}],
    logout: [{type:'path',d:'M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4'},{type:'path',d:'m16 17 5-5-5-5'},{type:'path',d:'M21 12H9'}],
    about: [{type:'circle',cx:12,cy:12,r:10},{type:'path',d:'M12 16v-4'},{type:'path',d:'M12 8h.01'}],
    info: [{type:'circle',cx:12,cy:12,r:10},{type:'path',d:'M12 16v-4'},{type:'path',d:'M12 8h.01'}],
    // player controls
    shuffle: [{type:'path',d:'M21 2l4 4-4 4M3 18h4.5c3.16 0 5.73-2.58 5.88-5.73L13.5 6',fill:'none',stroke:'currentColor',strokeWidth:2,strokeLinecap:'round',strokeLinejoin:'round'},{type:'path',d:'M21 10l4-4-4-4',fill:'none',stroke:'currentColor',strokeWidth:2,strokeLinecap:'round',strokeLinejoin:'round'},{type:'path',d:'M3 6h4.5c3.16 0 5.73 2.58 5.88 5.73L13.5 12',fill:'none',stroke:'currentColor',strokeWidth:2,strokeLinecap:'round',strokeLinejoin:'round'},{type:'path',d:'M21 14v4a2 2 0 0 1-2 2H5',fill:'none',stroke:'currentColor',strokeWidth:2,strokeLinecap:'round',strokeLinejoin:'round'}],
    // shuffle-lg: fa7-solid--random (public/fa7-solid--random.svg)
    'shuffle-lg': {v:'0 0 640 640', d:'M467.8 98.4c12-5 25.7-2.2 34.9 6.9l64 64c6 6 9.4 14.1 9.4 22.6s-3.4 16.6-9.4 22.6l-64 64c-9.2 9.2-22.9 11.9-34.9 6.9S448 268.9 448 256v-32h-32c-10.1 0-19.6 4.7-25.6 12.8L358 280l-40-53.3l21.2-28.3c18.1-24.2 46.6-38.4 76.8-38.4h32v-32c0-12.9 7.8-24.6 19.8-29.6M218 360l40 53.3l-21.2 28.3C218.7 465.8 190.2 480 160 480H96c-17.7 0-32-14.3-32-32s14.3-32 32-32h64c10.1 0 19.6-4.7 25.6-12.8zm284.6 174.6c-9.2 9.2-22.9 11.9-34.9 6.9S448 524.9 448 512v-32h-32c-30.2 0-58.7-14.2-76.8-38.4L185.6 236.8c-6-8.1-15.5-12.8-25.6-12.8H96c-17.7 0-32-14.3-32-32s14.3-32 32-32h64c30.2 0 58.7 14.2 76.8 38.4l153.6 204.8c6 8.1 15.5 12.8 25.6 12.8h32v-32c0-12.9 7.8-24.6 19.8-29.6s25.7-2.2 34.9 6.9l64 64c6 6 9.4 14.1 9.4 22.6s-3.4 16.6-9.4 22.6l-64 64z'},
    // prev: iconamoon--player-previous-fill (public/iconamoon--player-previous-fill.svg)
    prev: {v:'0 0 24 24', d:'M2.5 9.402c-2 1.155-2 4.041 0 5.196l9 5.196c1.515.875 3.317.259 4.102-1.096l1.898 1.096c2 1.155 4.5-.288 4.5-2.598V6.804c0-2.31-2.5-3.753-4.5-2.598l-1.898 1.096c-.785-1.355-2.587-1.971-4.102-1.096zM16 7.382v9.237l2.5 1.443a1 1 0 0 0 1.5-.866V6.804a1 1 0 0 0-1.5-.866z'},
    // 播放器图标使用 public/ 目录下的原版填充风格（iconamoon / tabler / icon-park-solid）
    play: {v:'0 0 24 24', d:'M19.5 14.598c2-1.155 2-4.041 0-5.196l-9-5.196C8.5 3.05 6 4.494 6 6.804v10.392c0 2.31 2.5 3.753 4.5 2.598z'},
    'play-lg': {v:'0 0 24 24', d:'M19.5 14.598c2-1.155 2-4.041 0-5.196l-9-5.196C8.5 3.05 6 4.494 6 6.804v10.392c0 2.31 2.5 3.753 4.5 2.598z'},
    pause: {v:'0 0 24 24', d:'M9 4H7a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2m8 0h-2a2 2 0 0 0-2 2v12a2 2 0 0 0 2 2h2a2 2 0 0 0 2-2V6a2 2 0 0 0-2-2'},
    next: {v:'0 0 24 24', d:'M5.5 5.938a1 1 0 0 0-1.5.866v10.392a1 1 0 0 0 1.5.866L8 16.62V7.38zm2.898-.636L6.5 4.206l-.5.866l.5-.866C4.5 3.05 2 4.494 2 6.804v10.392c0 2.31 2.5 3.753 4.5 2.598l1.898-1.096c.785 1.355 2.587 1.971 4.102 1.096l9-5.196c2-1.155 2-4.041 0-5.196l-9-5.196c-1.515-.875-3.317-.259-4.102 1.096'},
    repeat: {v:'0 0 24 24', d:'M4 12V9a3 3 0 0 1 3-3h13m-3-3l3 3l-3 3m3 3v3a3 3 0 0 1-3 3H4m3 3l-3-3l3-3', s:true},
    'repeat-1': [{type:'path',d:'M4 12V9a3 3 0 0 1 3-3h13m-3-3l3 3l-3 3m3 3v3a3 3 0 0 1-3 3H4m3 3l-3-3l3-3',fill:'none',stroke:'currentColor',strokeWidth:2},{type:'text',x:12,y:17,'text-anchor':'middle',fontSize:11,fontWeight:'bold',content:'1'}],
    // queue / list
    queue: {v:'0 0 24 24', d:'M4 5h16M4 11h16M4 17h10', s:true, extra:[{t:'path',d:'m4 12l4 3l-4 3z',f:'currentColor'}]},
    list: {v:'0 0 24 24', d:'M4 5h16M4 11h16M4 17h10', s:true, extra:[{t:'path',d:'m4 12l4 3l-4 3z',f:'currentColor'}]},
    // volume
    volume: [{type:'polygon',points:'11 5 6 9 2 9 2 15 6 15 11 19 11 5'},{type:'path',d:'M15.54 8.46a5 5 0 0 1 0 7.07'}],
    'volume-full': [{type:'polygon',points:'11 5 6 9 2 9 2 15 6 15 11 19 11 5'},{type:'path',d:'M15.54 8.46a5 5 0 0 1 0 7.07'},{type:'path',d:'M19.07 4.93a10 10 0 0 1 0 14.14'}],
    'volume-off': [{type:'polygon',points:'11 5 6 9 2 9 2 15 6 15 11 19 11 5'},{type:'line',x1:23,y1:9,x2:17,y2:15},{type:'line',x1:17,y1:9,x2:23,y2:15}],
    // search & close
    search: [{type:'circle',cx:11,cy:11,r:8},{type:'line',x1:21,y1:21,x2:16.65,y2:16.65}],
    close: [{type:'line',x1:18,y1:6,x2:6,y2:18},{type:'line',x1:6,y1:6,x2:18,y2:18}],
    minimize: [{type:'line',x1:5,y1:12,x2:19,y2:12}],
    maximize: [{type:'path',d:'M6 5h12a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z'}],
    restore: [{type:'path',d:'M8 8V6a2 2 0 0 1 2-2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2h-2'},{type:'path',d:'M6 8h10a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2v-8a2 2 0 0 1 2-2z'}],
    translate: [{type:'path',d:'m5 8 6 6'},{type:'path',d:'m4 14 6-6 2-3'},{type:'path',d:'M2 5h12'},{type:'path',d:'M7 2h1'},{type:'path',d:'m22 22-5-10-5 10'},{type:'path',d:'M14 18h6'}],
    // arrows
    check: [{type:'polyline',points:'20 6 9 17 4 12'}],
    'arrow-left': [{type:'path',d:'M19 12H5'},{type:'path',d:'M12 19l-7-7 7-7'}],
    // content
    music: [{type:'path',d:'M9 18V5l12-2v13'},{type:'circle',cx:6,cy:18,r:3},{type:'circle',cx:18,cy:16,r:3}],
    'music-note': 'M12 3v10.55c-.59-.34-1.27-.55-2-.55-2.21 0-4 1.79-4 4s1.79 4 4 4 4-1.79 4-4V7h4V3h-6z',
    folder: [{type:'path',d:'M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2z'}],
    cloud: {v:'0 -960 960 960', d:'M260-160q-91 0-155.5-63T40-377q0-78 47-139t123-78q25-92 100-149t170-57q117 0 198.5 81.5T760-520q69 8 114.5 59.5T920-340q0 75-52.5 127.5T740-160H260Zm0-80h480q42 0 71-29t29-71q0-42-29-71t-71-29h-60v-80q0-83-58.5-141.5T480-720q-83 0-141.5 58.5T280-520h-20q-58 0-99 41t-41 99q0 58 41 99t99 41Z'},
    user: [{type:'path',d:'M20 21v-2a4 4 0 0 0-4-4H8a4 4 0 0 0-4 4v2'},{type:'circle',cx:12,cy:7,r:4}],
    // actions
    add: [{type:'line',x1:12,y1:5,x2:12,y2:19},{type:'line',x1:5,y1:12,x2:19,y2:12}],
    refresh: [{type:'polyline',points:'23 4 23 10 17 10'},{type:'path',d:'M20.49 15a9 9 0 1 1-2.12-9.36L23 10'}],
    trash: [{type:'path',d:'M3 6h18'},{type:'path',d:'M5 6l1 14a3 3 0 0 0 3 3h6a3 3 0 0 0 3-3l1-14'},{type:'path',d:'M8 6V4a1 1 0 0 1 1-1h6a1 1 0 0 1 1 1v2'},{type:'line',x1:10,y1:11,x2:10,y2:17},{type:'line',x1:14,y1:11,x2:14,y2:17}],
    share: [{type:'circle',cx:18,cy:5,r:3},{type:'circle',cx:6,cy:12,r:3},{type:'circle',cx:18,cy:19,r:3},{type:'line',x1:8.59,y1:13.51,x2:15.42,y2:17.49},{type:'line',x1:15.41,y1:6.51,x2:8.59,y2:10.49}],
    link: [{type:'path',d:'M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71'},{type:'path',d:'M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71'}],
    more: [{type:'circle',cx:4,cy:12,r:2.4,fill:'currentColor',stroke:'none',strokeWidth:0},{type:'circle',cx:12,cy:12,r:2.4,fill:'currentColor',stroke:'none',strokeWidth:0},{type:'circle',cx:20,cy:12,r:2.4,fill:'currentColor',stroke:'none',strokeWidth:0}],
    menu: [{type:'line',x1:4,y1:5,x2:20,y2:5},{type:'line',x1:4,y1:12,x2:20,y2:12},{type:'line',x1:4,y1:19,x2:20,y2:19}],
    // heart
  'heart-off': [{type:'path',d:'M3 3l18 18M10.5 6.5L12 8l1.5-1.5a5 5 0 0 1 7 7l-2 2M6.2 6.2a5 5 0 0 0-2.7 7.3L12 22l4-4'}],
    heart: 'M20.84 4.61a5.5 5.5 0 0 0-7.78 0L12 5.67l-1.06-1.06a5.5 5.5 0 0 0-7.78 7.78l1.06 1.06L12 21.23l7.78-7.78 1.06-1.06a5.5 5.5 0 0 0 0-7.78z',
    'heart-filled': [{type:'path',d:'M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z', fill:'currentColor', stroke:'none', strokeWidth:0}],
    star: 'M12 2.6l2.95 6.01 6.62.94-4.8 4.65 1.15 6.57L12 17.68l-5.92 3.09 1.15-6.57-4.8-4.65 6.62-.94z',
    'star-outline': [{type:'path',d:'M12 2.6l2.95 6.01 6.62.94-4.8 4.65 1.15 6.57L12 17.68l-5.92 3.09 1.15-6.57-4.8-4.65 6.62-.94z', fill:'none', stroke:'currentColor', strokeWidth:1.8}],
    lyrics: [{type:'line',x1:4,y1:5,x2:20,y2:5},{type:'line',x1:4,y1:12,x2:14,y2:12},{type:'line',x1:4,y1:19,x2:20,y2:19}],
    empty: [{type:'circle',cx:12,cy:12,r:10},{type:'polyline',points:'12 6 12 12 16 14'}],
    'arrow-up': {v:'0 -960 960 960', d:'M440-647 244-451q-12 12-28 11.5T188-452q-11-12-11.5-28t11.5-28l264-264q6-6 13-8.5t15-2.5q8 0 15 2.5t13 8.5l264 264q11 11 11 27.5T772-452q-12 12-28.5 12T715-452L520-647v447q0 17-11.5 28.5T480-160q-17 0-28.5-11.5T440-200v-447Z'},
    disc: {v:'0 -960 960 960', d:'M480-300q75 0 127.5-52.5T660-480q0-75-52.5-127.5T480-660q-75 0-127.5 52.5T300-480q0 75 52.5 127.5T480-300Zm0-140q-17 0-28.5-11.5T440-480q0-17 11.5-28.5T480-520q17 0 28.5 11.5T520-480q0 17-11.5 28.5T480-440Zm0 360q-83 0-156-31.5T197-197q-54-54-85.5-127T80-480q0-83 31.5-156T197-763q54-54 127-85.5T480-880q83 0 156 31.5T763-763q54 54 85.5 127T880-480q0 83-31.5 156T763-197q-54 54-127 85.5T480-80Zm0-80q134 0 227-93t93-227q0-134-93-227t-227-93q-134 0-227 93t-93 227q0 134 93 227t227 93Zm0-320Z'},
    'queue-music': {v:'0 -960 960 960', d:'M640-160q-50 0-85-35t-35-85q0-50 35-85t85-35q11 0 21 1.5t19 6.5v-288q0-17 11.5-28.5T720-720h120q17 0 28.5 11.5T880-680q0 17-11.5 28.5T840-640h-80v360q0 50-35 85t-85 35ZM160-320q-17 0-28.5-11.5T120-360q0-17 11.5-28.5T160-400h240q17 0 28.5 11.5T440-360q0 17-11.5 28.5T400-320H160Zm0-160q-17 0-28.5-11.5T120-520q0-17 11.5-28.5T160-560h400q17 0 28.5 11.5T600-520q0 17-11.5 28.5T560-480H160Zm0-160q-17 0-28.5-11.5T120-680q0-17 11.5-28.5T160-720h400q17 0 28.5 11.5T600-680q0 17-11.5 28.5T560-640H160Z'},
    'library-music': {v:'0 -960 960 960', d:'M500-360q42 0 71-29t29-71v-220h80q17 0 28.5-11.5T720-720q0-17-11.5-28.5T680-760h-80q-17 0-28.5 11.5T560-720v180q-13-10-28-15t-32-5q-42 0-71 29t-29 71q0 42 29 71t71 29ZM320-240q-33 0-56.5-23.5T240-320v-480q0-33 23.5-56.5T320-880h480q33 0 56.5 23.5T880-800v480q0 33-23.5 56.5T800-240H320Zm0-80h480v-480H320v480ZM160-80q-33 0-56.5-23.5T80-160v-520q0-17 11.5-28.5T120-720q17 0 28.5 11.5T160-680v520h520q17 0 28.5 11.5T720-120q0 17-11.5 28.5T680-80H160Zm160-720v480-480Z'},
    'audio-quality': {v:'0 -960 960 960', d:'M280-280v-400q0-17 11.5-28.5T320-720q17 0 28.5 11.5T360-680v400q0 17-11.5 28.5T320-240q-17 0-28.5-11.5T280-280Zm160 160v-720q0-17 11.5-28.5T480-880q17 0 28.5 11.5T520-840v720q0 17-11.5 28.5T480-80q-17 0-28.5-11.5T440-120ZM120-440v-80q0-17 11.5-28.5T160-560q17 0 28.5 11.5T200-520v80q0 17-11.5 28.5T160-400q-17 0-28.5-11.5T120-440Zm480 160v-400q0-17 11.5-28.5T640-720q17 0 28.5 11.5T680-680v400q0 17-11.5 28.5T640-240q-17 0-28.5-11.5T600-280Zm160-160v-80q0-17 11.5-28.5T800-560q17 0 28.5 11.5T840-520v80q0 17-11.5 28.5T800-400q-17 0-28.5-11.5T760-440Z'},
    palette: {v:'0 -960 960 960', d:'M480-80q-82 0-155-31.5t-127.5-86Q143-252 111.5-325T80-480q0-83 32.5-156t88-127Q256-817 330-848.5T488-880q80 0 151 27.5t124.5 76q53.5 48.5 85 115T880-518q0 115-70 176.5T640-280h-74q-9 0-12.5 5t-3.5 11q0 12 15 34.5t15 51.5q0 50-27.5 74T480-80Zm0-400Zm-220 40q26 0 43-17t17-43q0-26-17-43t-43-17q-26 0-43 17t-17 43q0 26 17 43t43 17Zm120-160q26 0 43-17t17-43q0-26-17-43t-43-17q-26 0-43 17t-17 43q0 26 17 43t43 17Zm200 0q26 0 43-17t17-43q0-26-17-43t-43-17q-26 0-43 17t-17 43q0 26 17 43t43 17Zm120 160q26 0 43-17t17-43q0-26-17-43t-43-17q-26 0-43 17t-17 43q0 26 17 43t43 17ZM480-160q9 0 14.5-5t5.5-13q0-14-15-33t-15-57q0-42 29-67t71-25h70q66 0 113-38.5T800-518q0-121-92.5-201.5T488-800q-136 0-232 93t-96 227q0 133 93.5 226.5T480-160Z'},
  }
  let icon = $derived(ICONS[name])
  // 计算 viewBox 与根 SVG 属性（支持单 path 对象 v/s/d 简写）
  let iconViewBox = $derived(
    typeof icon === 'object' && !Array.isArray(icon) && icon.v ? icon.v : '0 0 24 24'
  )
  let iconIsStroke = $derived(
    typeof icon === 'object' && !Array.isArray(icon) && icon.s === true
  )
</script>
{#if icon}
  <svg viewBox={iconViewBox} width={size} height={size} fill="none" stroke="currentColor" stroke-width={strokeWidth} stroke-linecap="round" stroke-linejoin="round" class={className} {...rest}>
    {#if typeof icon === 'string'}
      <path d={icon} fill={fill !== 'none' ? 'currentColor' : 'none'} stroke={fill !== 'none' ? 'none' : 'currentColor'} stroke-width={fill !== 'none' ? 0 : strokeWidth}/>
    {:else if Array.isArray(icon)}
      {#each icon as el}
        {#if el.type === 'path'}
          <path d={el.d} fill={el.fill || 'none'} stroke={el.stroke || 'currentColor'} stroke-width={el.strokeWidth ?? strokeWidth} stroke-linecap={el.strokeLinecap ?? 'round'} stroke-linejoin={el.strokeLinejoin ?? 'round'} opacity={el.opacity ?? 1}/>
        {:else if el.type === 'circle'}
          <circle cx={el.cx} cy={el.cy} r={el.r} fill={el.fill || 'none'} stroke={el.stroke || 'currentColor'} stroke-width={el.strokeWidth ?? strokeWidth} opacity={el.opacity ?? 1}/>
        {:else if el.type === 'line'}
          <line x1={el.x1} y1={el.y1} x2={el.x2} y2={el.y2}/>
        {:else if el.type === 'polygon'}
          <polygon points={el.points} fill={el.fill || 'none'} stroke={el.stroke || 'currentColor'} stroke-width={el.strokeWidth ?? strokeWidth} opacity={el.opacity ?? 1}/>
        {:else if el.type === 'polyline'}
          <polyline points={el.points}/>
        {:else if el.type === 'text'}
          <text x={el.x} y={el.y} text-anchor={el['text-anchor'] || 'middle'} font-size={el.fontSize || 11} font-weight={el.fontWeight || 'bold'} fill="currentColor" stroke="none">{el.content}</text>
        {/if}
      {/each}
    {:else if typeof icon === 'object'}
      <!-- 单 path 对象简写：{v, d, s, extra}  s=true 表示描边图标，否则填充 -->
      <path d={icon.d} fill={iconIsStroke ? 'none' : 'currentColor'} stroke={iconIsStroke ? 'currentColor' : 'none'} stroke-width={iconIsStroke ? (icon.strokeWidth ?? strokeWidth) : 0} stroke-linecap="round" stroke-linejoin="round"/>
      {#if icon.extra}
        {#each icon.extra as el}
          {#if el.t === 'path'}
            <path d={el.d} fill={el.f || 'currentColor'} stroke="none"/>
          {/if}
        {/each}
      {/if}
    {/if}
  </svg>
{/if}
