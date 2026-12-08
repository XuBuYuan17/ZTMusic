/** Low-resolution matte metaball raster. Pure math; no DOM or GPU dependency. */
/** @param {number} width @param {number} height @param {number} [longSide] @returns {[number, number]} */
export function orbDimensions(width, height, longSide = 192) {
  const scale = longSide / Math.max(1, width, height);
  return [Math.max(1, Math.round(width * scale)), Math.max(1, Math.round(height * scale))];
}

/** @param {readonly (readonly number[])[]} colors @returns {number[][]} */
export function orbColors(colors) {
  const palette = colors.length ? colors : [[52,77,101],[110,58,83],[65,93,88],[35,39,54]];
  return Array.from({length:4}, (_,i)=>{
    const c=palette[i%palette.length];
    const peak=Math.max(1,...c);
    const strength=[95,108,79,88][i];
    // Preserve hue, but give dark and nearly monochromatic covers a readable matte surface.
    return c.map(v=>12 + strength*(.77*v/peak + .13));
  });
}

/** @param {number} width @param {number} height @param {number} time @returns {number[][]} */
export function orbPose(width,height,time) {
  const unit=Math.min(width,height);
  const wide=width>=height;
  const a=time*.29;
  const gap=.61+.24*Math.cos(a);
  const angle=(wide?-.20:1.34)+.29*Math.sin(a*.73);
  const dx=Math.cos(angle)*gap*unit*.5,dy=Math.sin(angle)*gap*unit*.5;
  const cx=width*.50+unit*.10*Math.sin(a*.51);
  const cy=height*.48+unit*.07*Math.cos(a*.83);
  return [
    [cx-dx,cy-dy,unit*(.32+.025*Math.sin(a*.81))],
    [cx+dx,cy+dy,unit*(.35+.025*Math.cos(a*.69))],
    [width*.04+unit*.12*Math.sin(a*.62+1.1),height*.18+unit*.12*Math.cos(a*.71),unit*.33],
    [width*.93+unit*.11*Math.cos(a*.79),height*.87+unit*.13*Math.sin(a*.58+2),unit*.39],
  ];
}

/** @param {number} a @param {number} b @param {number} k */
function softMax(a,b,k) {
  const d=Math.max(k-Math.abs(a-b),0)/k;
  return Math.max(a,b)+d*d*k*.25;
}

/** @param {number} a @param {number} b @param {number} x */
function smooth(a,b,x) {
  const v=Math.min(1,Math.max(0,(x-a)/(b-a)));
  return v*v*(3-2*v);
}

/** @param {Uint8ClampedArray} data @param {number} width @param {number} height @param {number} time @param {number[][]} colors */
export function paintOrbFrame(data,width,height,time,colors) {
  const spheres=orbPose(width,height,time);
  const base=colors[3];
  const values=new Float64Array(4),lights=new Float64Array(4);
  // Precompute per-axis distances; no per-pixel object creation or trigonometry.
  const xs=spheres.map(([cx,,r])=>Float64Array.from({length:width},(_,x)=>(x-cx)/r));
  const ys=spheres.map(([,cy,r])=>Float64Array.from({length:height},(_,y)=>(y-cy)/r));
  for(let y=0;y<height;y++){
    for(let x=0;x<width;x++){
      let max=-1e9,field=-1e9;
      for(let j=0;j<4;j++){
        const u=xs[j][x],v=ys[j][y];
        const value=1-u*u-v*v;
        values[j]=value;
        max=Math.max(max,value);
        field=softMax(field,value,.32);
        // Broad, directional matte highlight on the sphere; no metallic glare.
        const z=Math.sqrt(Math.max(0,value));
        lights[j]=.60+.37*Math.max(0,-.42*u-.48*v+.76*z);
      }
      const surface=smooth(-.065,.075,field);
      const halo=smooth(-.68,-.10,field)*.20;
      const edge=smooth(-.03,.24,field);
      let rr=0,gg=0,bb=0,weight=0;
      for(let j=0;j<4;j++){
        const w=Math.max(0,1-(max-values[j])/.63);
        const s=w*w;
        const color=colors[j],light=lights[j]*(.84+.16*edge);
        rr+=s*color[0]*light;gg+=s*color[1]*light;bb+=s*color[2]*light;weight+=s;
      }
      const opacity=surface+(1-surface)*halo;
      // Dark, readable canvas even with pure white artwork. Keep right side quieter on desktop.
      const veil=width>=height?1-.16*smooth(.46,1,x/width):1-.11*smooth(.46,1,y/height);
      const n=(y*width+x)*4;
      data[n]=(9+base[0]*.19+(rr/weight-9-base[0]*.19)*opacity)*veil;
      data[n+1]=(10+base[1]*.19+(gg/weight-10-base[1]*.19)*opacity)*veil;
      data[n+2]=(13+base[2]*.19+(bb/weight-13-base[2]*.19)*opacity)*veil;
      data[n+3]=255;
    }
  }
}
