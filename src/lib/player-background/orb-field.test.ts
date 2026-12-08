import assert from 'node:assert/strict'
import { orbColors, orbDimensions, orbPose, paintOrbFrame } from './orb-field.js'

assert.deepEqual(orbDimensions(1920,1080),[192,108])
assert.deepEqual(orbDimensions(390,844),[89,192])
assert.deepEqual(orbDimensions(0,0),[1,1])
const palette=orbColors([[255,0,0],[0,255,0],[0,0,255],[255,255,255]])
const [w,h]=orbDimensions(1920,1080)
const first=new Uint8ClampedArray(w*h*4),next=new Uint8ClampedArray(first.length)
paintOrbFrame(first,w,h,0,palette)
paintOrbFrame(next,w,h,12,palette)
assert.notDeepEqual(first,next)
for(let i=0;i<first.length;i++) {
  if(i%4===3) assert.equal(first[i],255)
  else assert.ok(first[i]!<=120)
}
for(const [width,height] of [[192,108],[89,192]] as const) {
  const far=orbPose(width,height,0),near=orbPose(width,height,Math.PI/.29)
  const distance=(p:number[][])=>Math.hypot(p[0]![0]!-p[1]![0]!,p[0]![1]!-p[1]![1]!)
  const radii=(p:number[][])=>p[0]![2]!+p[1]![2]!
  assert.ok(distance(far)>radii(far))
  assert.ok(distance(near)<radii(near))
}
assert.equal(orbColors([]).length,4)
assert.equal(orbColors([[0,0,0]]).length,4)
console.log('orb field: bounded raster, moving collision geometry and readable colors passed')
