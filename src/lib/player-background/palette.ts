type RGB = [number, number, number]
type Lab = [number, number, number]
export interface CoverPalette { colors: RGB[] }
export const DEFAULT_PALETTE: CoverPalette = { colors: [[52,77,101],[110,58,83],[65,93,88],[35,39,54]] }
const linear = (v: number) => { const x = v / 255; return x <= .04045 ? x / 12.92 : ((x + .055) / 1.055) ** 2.4 }
export function luminance(rgb: RGB): number {
  return .2126 * linear(rgb[0]) + .7152 * linear(rgb[1]) + .0722 * linear(rgb[2])
}
export function contrast(a: RGB, b: RGB): number {
  const x = luminance(a), y = luminance(b)
  return (Math.max(x,y)+.05) / (Math.min(x,y)+.05)
}
function lab(rgb: RGB): Lab {
  const [r,g,b] = rgb.map(linear) as RGB
  const l = Math.cbrt(.4122214708*r+.5363325363*g+.0514459929*b)
  const m = Math.cbrt(.2119034982*r+.6806995451*g+.1073969566*b)
  const s = Math.cbrt(.0883024619*r+.2817188376*g+.6299787005*b)
  return [.2104542553*l+.793617785*m-.0040720468*s,1.9779984951*l-2.428592205*m+.4505937099*s,.0259040371*l+.7827717662*m-.808675766*s]
}
const distance = (a: Lab,b: Lab) => (a[0]-b[0])**2 + (a[1]-b[1])**2 + (a[2]-b[2])**2
/** Quantized histogram + deterministic perceptual diversity. Ignore transparent pixels. */
export function representativeColors(data: ArrayLike<number>): RGB[] {
  const bins = new Map<number,{rgb:RGB; count:number}>()
  for(let i=0;i+3<data.length;i+=4) {
    if(data[i+3]! < 128) continue
    const r=data[i]!,g=data[i+1]!,b=data[i+2]!
    const key=((r>>5)<<6)|((g>>5)<<3)|(b>>5)
    const item=bins.get(key) ?? {rgb:[0,0,0],count:0}
    item.rgb[0]+=r;item.rgb[1]+=g;item.rgb[2]+=b;item.count++
    bins.set(key,item)
  }
  const samples=[...bins.values()].map(item=> {
    const rgb=item.rgb.map(v=>Math.round(v/item.count)) as RGB
    return { rgb, count:item.count, lab:lab(rgb) }
  }).sort((a,b)=>b.count-a.count)
  if(!samples.length) return DEFAULT_PALETTE.colors.map(c=>[...c] as RGB)
  const picked=[samples[0]!]
  while(picked.length<5 && picked.length<samples.length) {
    let best: typeof samples[number] | undefined, score=-1
    for(const sample of samples) {
      if(picked.includes(sample)) continue
      const d=Math.min(...picked.map(p=>distance(p.lab,sample.lab)))
      const next=d*Math.sqrt(sample.count)
      if(next>score){best=sample;score=next}
    }
    if(!best || score<.0005) break
    picked.push(best)
  }
  return picked.map(p=>p.rgb)
}
export function darkColor(rgb: RGB, ceiling=105): RGB {
  const max=Math.max(...rgb,1), factor=Math.min(1,ceiling/max)
  return rgb.map(v=>Math.round(v*factor)) as RGB
}
export function cssColor(rgb: RGB): string { return 'rgb('+rgb.join(',')+')' }

/** Five overlapping color fields, retaining cover hue and tonal differences.
 *  Very dark and monochrome art gets tonal variations, not unrelated accent colors.
 *  Bound each field's luminance before compositing to preserve white lyric contrast.
 */
export function flowColors(palette: CoverPalette): { base: RGB; fields: RGB[] } {
  const colors = palette.colors.length ? palette.colors : DEFAULT_PALETTE.colors
  const darkest = colors.reduce((a,b)=>luminance(a)<=luminance(b)?a:b)
  const base = darkest.map(v=>Math.round(12+v*.095)) as RGB
  const strengths = [126, 110, 140, 94, 120]
  const fields = strengths.map((strength,i)=>{
    const source=colors[i%colors.length]!
    const peak=Math.max(...source)
    const mix=peak<1 ? [1,1,1] : source.map(v=>v/peak)
    const target=strength*(.53+.47*Math.sqrt(peak/255))
    const rgb=mix.map(v=>Math.round(13+v*target)) as RGB
    // Relative luminance 0.14 gives white text a contrast of at least 5.5:1.
    const factor=luminance(rgb)>.14 ? Math.sqrt(.14/luminance(rgb)) : 1
    let result=rgb.map(v=>Math.floor(v*factor)) as RGB
    while(luminance(result)>.14) result=result.map(v=>Math.floor(v*.98)) as RGB
    return result
  })
  return {base,fields}
}
/** Compare final render colors, not object identity or cover URL. */
export function sameFlowColors(a: ReturnType<typeof flowColors>, b: ReturnType<typeof flowColors>): boolean {
  return a.base.every((value, i) => value === b.base[i]) &&
    a.fields.length === b.fields.length &&
    a.fields.every((field, i) => field.every((value, j) => value === b.fields[i]?.[j]))
}

export interface LiquidColors { base: RGB; blobs: [RGB, RGB, RGB]; glow: RGB }

function rgbToHsl(rgb: RGB): [number, number, number] {
  const r = rgb[0] / 255, g = rgb[1] / 255, b = rgb[2] / 255
  const max = Math.max(r, g, b), min = Math.min(r, g, b)
  const l = (max + min) / 2
  if (max === min) return [0, 0, l]
  const d = max - min
  const s = l > .5 ? d / (2 - max - min) : d / (max + min)
  const h = max === r ? (g - b) / d + (g < b ? 6 : 0) : max === g ? (b - r) / d + 2 : (r - g) / d + 4
  return [h / 6, s, l]
}

function hslToRgb(h: number, s: number, l: number): RGB {
  const hue = ((h % 1) + 1) % 1
  if (s <= 0) { const v = Math.round(l * 255); return [v, v, v] }
  const q = l < .5 ? l * (1 + s) : l + s - l * s
  const p = 2 * l - q
  const channel = (t: number) => {
    const x = ((t % 1) + 1) % 1
    const v = x < 1 / 6 ? p + (q - p) * 6 * x : x < 1 / 2 ? q : x < 2 / 3 ? p + (q - p) * (2 / 3 - x) * 6 : p
    return Math.round(v * 255)
  }
  return [channel(hue + 1 / 3), channel(hue), channel(hue - 1 / 3)]
}

/** Three saturated liquid blobs + deep base + cover glow.
 *  Neutral and light covers borrow an accent hue family so the blurred field never turns muddy gray. */
export function liquidColors(palette: CoverPalette): LiquidColors {
  const colors = palette.colors.length ? palette.colors : DEFAULT_PALETTE.colors
  const darkest = colors.reduce((a, b) => luminance(a) <= luminance(b) ? a : b)
  const base = darkest.map(v => Math.round(7 + v * .1)) as RGB
  const fallbackHues = [353 / 360, 286 / 360, 28 / 360]
  const picked = Array.from({ length: 3 }, (_, index) => colors[index % colors.length]!)
  const blobs = picked.map((source, index) => {
    const [hue, sat, light] = rgbToHsl(source)
    const neutral = sat < .18 || (light > .82 && sat < .3)
    const nextHue = neutral ? fallbackHues[index]! : hue
    const nextSat = neutral ? .58 : Math.min(.9, Math.max(.44, sat * 1.25 + .12))
    const nextLight = Math.min(.5, Math.max(.34, light * .72 + .12))
    return hslToRgb(nextHue, nextSat, nextLight)
  }) as [RGB, RGB, RGB]
  const [gh, gs] = rgbToHsl(picked[0]!)
  const glow = hslToRgb(gs < .18 ? fallbackHues[0]! : gh, Math.max(.5, Math.min(.85, gs * 1.2)), .6)
  return { base, blobs, glow }
}

export function sameLiquidColors(a: LiquidColors, b: LiquidColors): boolean {
  return a.base.every((value, i) => value === b.base[i]) &&
    a.glow.every((value, i) => value === b.glow[i]) &&
    a.blobs.every((blob, i) => blob.every((value, j) => value === b.blobs[i]?.[j]))
}
const cache=new Map<string,CoverPalette>()
const pending=new Map<string,Promise<CoverPalette|null>>()
export function extractPalette(url: string): Promise<CoverPalette|null> {
  if(!url) return Promise.resolve(null)
  const cached=cache.get(url)
  if(cached){cache.delete(url);cache.set(url,cached);return Promise.resolve(cached)}
  const ongoing=pending.get(url);if(ongoing)return ongoing
  const promise=new Promise<CoverPalette|null>(resolve=>{
    const img=new Image()
    let finished=false
    const done=(result:CoverPalette|null)=>{
      if(finished)return
      finished=true;clearTimeout(timeout);img.onload=img.onerror=null;resolve(result)
    }
    const timeout=setTimeout(()=>done(null),5000)
    img.crossOrigin='anonymous'
    img.onload=()=>{
      try {
        const canvas=document.createElement('canvas');canvas.width=canvas.height=48
        const ctx=canvas.getContext('2d',{willReadFrequently:true})
        if(!ctx){done(null);return}
        ctx.drawImage(img,0,0,48,48)
        const colors=representativeColors(ctx.getImageData(0,0,48,48).data)
        done({colors})
      }catch{done(null)}
    }
    img.onerror=()=>done(null)
    img.src=url
  }).then(result=>{
    pending.delete(url)
    if(result){cache.set(url,result);if(cache.size>24)cache.delete(cache.keys().next().value!)}
    return result
  })
  pending.set(url,promise)
  return promise
}
