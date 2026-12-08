import assert from 'node:assert/strict'
import { attachPlaylistDismiss } from './mobile-navigation-motion.ts'
const callbacks = new Map<string, (event: any) => void>()
const pending: Array<{ resolve: () => void; reject: () => void }> = []
const style = { transform: '', willChange: '', removeProperty(name: string) {
  if (name === 'transform') this.transform = ''
  if (name === 'will-change') this.willChange = ''
}}
let captured = false
const rect = {left:0,top:0,right:390,bottom:800,width:390,height:800}
const page = {
  style, closest: () => ({scrollTop:0}), getBoundingClientRect: () => rect,
  setPointerCapture() { captured = true }, hasPointerCapture: () => captured,
  releasePointerCapture() { captured = false },
  addEventListener: (name: string, callback: (event: any) => void) => callbacks.set(name, callback),
  removeEventListener: (name: string) => callbacks.delete(name),
  animate() {
    let resolve!: () => void, reject!: () => void
    const finished = new Promise<void>((ok, fail) => { resolve = ok; reject = fail })
    pending.push({resolve,reject})
    return {finished,cancel:reject}
  },
} as unknown as HTMLElement
Object.defineProperty(globalThis,'window',{configurable:true,value:{innerWidth:390,innerHeight:800}})
const event = (y:number,type:string,timeStamp:number) => ({pointerId:1,button:0,isPrimary:true,clientX:10,clientY:y,type,timeStamp,target:{closest:()=>null},preventDefault(){},stopPropagation(){}})
const emit = (type:string,y:number,time:number) => callbacks.get(type)!(event(y,type,time))
let commits = 0
const cleanup = attachPlaylistDismiss(page,{rect,radius:'22px',viewportWidth:390,viewportHeight:800},async () => { commits++ },true)
emit('pointerdown',0,0);emit('pointermove',40,300);emit('pointerup',40,500)
assert.equal(pending.length,1)
emit('pointerdown',0,600);emit('pointermove',60,800)
await new Promise<void>(resolve => setImmediate(resolve))
assert.equal(style.transform,'translate3d(0,60px,0)','cancelled rebound cannot reset a newer drag')
emit('pointerup',300,900)
assert.equal(pending.length,2)
pending[1]!.resolve()
cleanup()
await new Promise<void>(resolve => setImmediate(resolve))
assert.equal(commits,0,'removed detail cannot navigate after its animation completes')
assert.equal(style.transform,'')
assert.equal(callbacks.size,0)
console.log('gesture lifecycle: stale rebound and detached dismissal blocked')
