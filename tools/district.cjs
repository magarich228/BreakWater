// Rebuild the editor scene after changing the block plan.
const fs=require('fs')
let resources='', nodes='', serial=0, cache=new Map()
function res(type,body){
 const key=type+body
 if(!cache.has(key)){
  const id='r'+cache.size
  resources+='[sub_resource type="'+type+'" id="'+id+'"]\n'+body+'\n\n'
  cache.set(key,'SubResource("'+id+'")')
 }
 return cache.get(key)
}
function node(name,type='Node3D',parent='.',pos=[0,0,0],props=''){
 nodes+='[node name="'+name+'" type="'+type+'"'+(parent?' parent="'+parent+'"':'')+']\nposition = Vector3('+pos+')\n'+props+'\n\n'
 return parent==='.'?name:parent+'/'+name
}
node('Microdistrict','Node3D','')
for(let n of ['Spawns','Flags','Stairs','Mounts','Ladders','Glass'])node(n)
const paint=c=>res('ShaderMaterial','shader = ExtResource("weather")\nshader_parameter/tint = Color('+c.match(/../g).map(x=>parseInt(x,16)/255)+',1)')
const mat=c=>res('StandardMaterial3D','albedo_color = Color('+c.match(/../g).map(x=>parseInt(x,16)/255)+ (c.length===6?',1)':')\ntransparency = 1\ncull_mode = 2\nmetallic_specular = 0.62\nroughness = 0.24'))
const fixtures = node('Fixtures')
let fixtureCount = 0
function pendant(at, ceilingY, violet=false, distant=false) {
 const fixture = node('Pendant'+fixtureCount++, 'Node3D', fixtures, at)
 const bulbColor = violet ? '0.68,0.29,1,1' : '1,0.87,0.66,1'
 const bulbMaterial = res('StandardMaterial3D',
  'albedo_color = Color('+bulbColor+')\nemission_enabled = true\nemission = Color('+bulbColor+')\nemission_energy_multiplier = 1.7')
 const bulb = res('SphereMesh','radius = 0.057\nheight = 0.114\nradial_segments = 8\nrings = 4\nmaterial = '+bulbMaterial)
 const metal = res('StandardMaterial3D','albedo_color = Color(0.15,0.14,0.13,1)\nroughness = 0.86')
 const socket = res('CylinderMesh','top_radius = 0.037\nbottom_radius = 0.037\nheight = 0.062\nradial_segments = 8\nmaterial = '+metal)
 const length = Math.max(0.1,Number((ceilingY-at[1]-0.08).toFixed(3)))
 const cord = res('CylinderMesh','top_radius = 0.009\nbottom_radius = 0.009\nheight = '+length+'\nradial_segments = 5\nmaterial = '+metal)
 node('Bulb','MeshInstance3D',fixture,[0,0,0],'cast_shadow = 0\nmesh = '+bulb)
 node('Socket','MeshInstance3D',fixture,[0,0.062,0],'cast_shadow = 0\nmesh = '+socket)
 node('Cord','MeshInstance3D',fixture,[0,0.08+length/2,0],'cast_shadow = 0\nmesh = '+cord)
 node('Light','OmniLight3D',fixture,[0,-0.045,0],
  'light_color = Color('+(violet ? '0.63,0.23,1,1' : '1,0.83,0.63,1')+')\nlight_energy = '+(distant ? 2.25 : (violet ? 3.0 : 1.45))+
  '\nomni_range = '+(distant ? 1.6 : (violet ? 3.65 : 3.35))+'\nomni_attenuation = 1.45'+
  (violet && !distant ? '\nshadow_enabled = true' : ''))
}
let group, batches
function begin(n){group=node(n,'StaticBody3D','.',[0,0,0],'collision_layer = 2');batches={}}
function end(){
 for(let [color,items] of Object.entries(batches)){
 const mesh=res('BoxMesh','material = '+paint(color))
 const mm=res('MultiMesh','transform_format = 1\nmesh = '+mesh+'\ninstance_count = '+items.length+'\nbuffer = PackedFloat32Array('+items+')')
 node('Finish'+color,'MultiMeshInstance3D',group,[0,0,0],'multimesh = '+mm)
 }
}
function box(x,y,z,w,h,d,c,solid=true){
 if(solid)node('Solid'+serial++,'CollisionShape3D',group,[x,y,z],'shape = '+res('BoxShape3D','size = Vector3('+[w,h,d]+')'))
 ;(batches[c]??=[]).push([w,0,0,x,0,h,0,y,0,0,d,z])
}
const grey='878584', dark='393d40', wood='875f46', cream='d2c8a9', teal='536268', red='805c50'
function beam(a,b,w,c){
 const [x,y,z]=b.map((v,i)=>v-a[i]),len=Math.hypot(x,y,z),l=Math.hypot(x,z)||1
 ;(batches[c]??=[]).push([w*z/l,x,-w*x*y/l/len,a[0]+x/2,0,y,w*l/len,a[1]+y/2,-w*x/l,z,-w*z*y/l/len,a[2]+z/2])
}
begin('District')
box(0,-.25,0,88,.5,88,'797460')
box(0,-.53,0,160,1,160,'77736c',false)
for(let s of [-1,1]){
 box(44*s,1.6,0,.4,3.2,88,grey)
 box(0,1.6,44*s,88,3.2,.4,grey)
 let home=node('Base'+(s+1),'Marker3D','Spawns',[s*39,0,0])
 for(let z=-10;z<=10;z+=2)for(let x of [38,40,42])node('Spawn'+serial++,'Marker3D',home,[s*(x-39),0,z])
 for(let z of [-8,0,8])box(36*s,1.7,z,.32,3.4,6,grey)
 for(let z of [-12,12])box(40*s,1.5,z,6,3,.3,grey)
 // Service yards behind each block. Staggered shelter breaks the north–south sightline.
 for(let z of [-17,16]){
 const x=s*(z*s>0?31:34)
 box(x,1.04,z,5.6,2.08,.23,'77756d')
 box(x,2.11,z,5.68,.105,.36,dark,false)
 box(x+s*2.7,.81,z+s*1.53,.24,1.62,3.17,'77756d')
 box(x+s*2.7,1.64,z+s*1.53,.35,.08,3.19,dark,false)
 box(x-s*1.3,.57,z+s*1.3,1.7,1.14,1.2,'3c4841')
 box(x-s*1.3,1.16,z+s*1.3,1.8,.12,1.3,dark)
 }
 for(let z of [-26,26]){
 box(s*19,.99,z,5.6,1.98,.37,grey)
 box(s*(z*s>0?13:24),.83,z+s*2.2,3.3,1.66,.35,red)
 }
 // Garage rows with alternating open bays, shelves, tools and spare tyres.
 for(let x=-30;x<=30;x+=6){
 const c=[teal,red,'686c59','706c65'][(x+30)/6%4]
 const through=x===0||x===24*s
 if(through){
 box(x-1.85,1.46,s*36,2.34,2.92,.21,grey);box(x+1.85,1.46,s*36,2.34,2.92,.21,grey)
 box(x,2.64,s*36,1.38,.58,.21,grey)
 }else box(x,1.46,s*36,6.04,2.92,.21,grey)
 for(let j of [-1,1]){
 const wall=x+j*3
 if(Math.abs(wall)===9){
 box(wall,1.45,s*30.9,.22,2.9,1.9,c);box(wall,1.45,s*35.1,.22,2.9,1.9,c)
 box(wall,2.65,s*33,.22,.52,2.38,c)
 }else box(wall,1.46,s*33,.22,2.92,6.22,c)
 }
 box(x,3,s*33,6,.22,6.25,dark)
 if(x%12&&x!==6*s&&x!==-6*s){
 box(x,1.44,s*30,5.7,2.88,.18,c)
 for(let k=-2;k<=2;k++)box(x+k*1.35,1.4,s*29.88,.07,2.8,.1,dark,false)
 box(x+.26,1.32,s*29.86,.42,.12,.08,grey,false)
 }else{
 box(x-2.25,1.46,s*30,1.45,2.92,.22,c)
 if(x===0){
 box(x-1.8,.47,s*34.7,1.55,.94,1.15,wood)
 box(x-1.9,1.11,s*34.72,.59,.31,.41,red,false)
 }else if(x*s>0){
 box(x-1.85,.49,s*34.3,1.0,.98,2.15,teal)
 for(let k=0;k<3;k++)box(x-1.85,1.04,s*(33.7+k*.59),.31,.17,.42,grey,false)
 }else{
 box(x-.8,.57,s*34.02,1.78,.74,2.8,'79644d');box(x-.8,1.19,s*34.4,1.72,.57,1.34,dark)
 box(x-.78,1.5,s*34.4,1.72,.1,1.4,'79644d',false)
 }
 for(let k=0;k<6;k++)box(x-2.2+k*.26,1.28,s*35.8,.07,.45,.12,k%2?dark:red,false)
 for(let k=0;k<3;k++)box(x+1.86,.22+k*.43,s*34,1,.41,1,'262527')
 box(x+1.7,1.8,s*35.6,2,.1,.6,wood)
 for(let k=0;k<4;k++)box(x+1.2+k*.35,2.05,s*35.6,.27,.39,.33,k%2?teal:cream,false)
 }
 }
 for(let x of [-27,-15,-3,9,21,32,39]){
 const z=s*(Math.abs(x)%4<2?40.6:38.2)
 // A bin enclosure with a solid back and a short return along the alley.
 box(x,.98,z,.22,1.96,3.8,grey)
 box(x+1.35,.98,z+s*1.82,2.82,1.96,.21,grey)
 box(x+1.22,.58,z+s*.85,1.68,1.16,1.13,teal)
 box(x+1.22,1.20,z+s*.85,1.82,.13,1.25,dark,false)
 }
 for(let z=-39;z<=39;z+=6){
 let x=s*(Math.abs(z)<14?43:38+Math.sin(z)*3)
 box(x,3,z,.32,6,.32,'413931')
 for(let i=0;i<13;i++){
 let a=i*2.4+z,b=[x+Math.sin(a)*2.1,4+i*.34,z+Math.cos(a)*2.2]
 beam([x,2.6+i*.24,z],b,.095,'473e38')
 beam(b,[b[0]+.7,b[1]+1,b[2]+.45],.048,dark)
 beam(b,[b[0]-.6,b[1]+1.5,b[2]-.5],.043,dark)
 }
 }
 for(let x of [s*2.9,s*34])for(let z of [-26,-9,8,25]){
 box(x,3,z,.16,6,.16,dark)
 beam([x,5.4,z],[x+s,6.1,z],.085,dark)
 box(x+s,6.1,z,.88,.14,.38,'ffbd66',false)
 node('Lamp'+serial++,'OmniLight3D','.',[x+s,5.85,z],'light_color = Color(1,0.51,0.19,1)\nlight_energy = 4.2\nomni_range = 10.0\nomni_attenuation = 0.6')
 if(z<25)for(let k=0;k<8;k++){
 const cord=i=>[x,5.9-.83*Math.sin(i*Math.PI/8),z+17*i/8]
 beam(cord(k),cord(k+1),.035,dark)
 }
 }
 for(let k=0;k<9;k++){
 let x=k*13-52,h=14+6*Math.cos(k)
 box(x,h/2,62.5*s,12,h,9.0,'535862',false)
 box(x,0.28,57.1*s,12,0.56,0.30,'535862',false)
 // Cut the decorative façade around recessed windows with real fixtures.
 for(let i=2;i+0.66<h;i+=3){
  box(x,i-1.08,57.1*s,12,0.92,0.30,'535862',false)
  box(x,i+1.08,57.1*s,12,0.92,0.30,'535862',false)
  for(let j=-5;j<=5;j+=2)box(x+j,i,57.1*s,j===-5||j===5?1.36:0.72,1.28,0.30,'535862',false)
  for(let j=-4;j<=4;j+=2){
   const violet=(i+j+k*2+s)%23===0
   const lit=violet || (k%2===0 && (i+j*2+k+s)%11===0)
   if(lit){
    box(x+j,i-0.64,57.55*s,1.31,0.11,0.98,'8b8276',false)
    box(x+j,i+0.64,57.55*s,1.31,0.11,0.98,'8b8276',false)
    node('BackdropPane'+serial++,'MeshInstance3D','.',[x+j,i,56.93*s],
      'cast_shadow = 0\nmesh = '+res('BoxMesh','size = Vector3(1.28,1.25,0.04)\nmaterial = '+mat('aab9c750')))
    pendant([x+j,i+0.25,57.32*s],i+0.61,violet,true)
   }else box(x+j,i,57.02*s,1.28,1.25,0.09,'303743',false)
  }
 }
 const highest = 2+3*Math.floor((h-2.67)/3)
 const remainder = h-highest-1.54
 if(remainder>0)box(x,h-remainder/2,57.1*s,12,remainder,0.30,'535862',false)
 }
 for(let x of [6,31]){
 box(x*s,.012,0,6,.024,65,'494748',false)
 for(let i=0;i<42;i++)box(x*s+Math.sin(i*53)*2,.03,i*1.5-31,.25+(i%5)*.24,.014,.28+i%3*.23,i%3?dark:'605b52',false)
 for(let z of [-25,-16,-6,9,21]){
 let a=x*s+(z%3)*.65,b=z+s*2,c=[teal,cream,red,'344154'][Math.abs(z)%4]
 if((x===6 && z===-16)||(x===31&&z===9)){
 const cab=x===6?'ae8651':'6c8489', cargo=x===6?cab:'b6af9d'
 box(a,.65,b,1.95,.76,5.25,dark)
 box(a,1.43,b+.72,1.99,1.63,3.55,cargo)
 box(a,1.4,b-1.66,1.92,1.36,1.26,cab)
 box(a,1.05,b-2.35,1.95,.49,.32,cab)
 box(a,1.64,b-2.298,1.65,.55,.033,'36434a',false)
 box(a,.69,b-2.633,1.95,.23,.09,dark,false)
 box(a,1.17,b+2.49,.045,1.15,.048,dark,false)
 for(let j of [-1,1]){
 box(a+j*.967,1.62,b-1.64,.045,.58,.86,'36434a',false)
 box(a+j*.71,1.005,b-2.526,.38,.175,.038,cream,false)
 box(a+j*.78,.94,b+2.515,.2,.29,.05,red,false)
 for(let k of [-1,1])box(a+j*.92,.335,b+k*1.63,.32,.67,.67,'232326',false)
 }
 continue
 }
 box(a,.58,b,1.85,.68,4.35,c);box(a,1.2,b,1.7,.58,2.34,'293841')
 box(a,1.52,b,1.78,.09,2.42,c,false)
 for(let j of [-1,1]){
 box(a,.57,b+j*2.19,1.88,.17,.1,dark,false)
 box(a,1.2,b+j*.55,1.75,.58,.1,c,false)
 for(let k of [-1,1]){
 box(a+j*.84,.32,b+k*1.39,.28,.64,.65,'222324',false)
 box(a+j*.59,.78,b+k*2.2,.37,.18,.07,k>0?red:cream,false)
 }
 }
 }
 }
}
// Repair pit, playground and fenced bin shelter split the courtyard sight line.
for(let j of [-1,1]){
 box(j*1.6,.65,17,.15,1.3,4,teal)
 box(j*.74,.56,17,1.3,1.12,1.6,'3c5249')
 box(j*.74,1.15,17,1.35,.1,1.65,dark,false)
 box(j*1.5,.57,-17,.3,1.14,4.7,grey)
 for(let k=0;k<6;k++)box(j*1.5,1.17,-19+k*.76,.32,.08,.37,'bc8e3f',false)
}
box(0,1.1,19,3.3,2.2,.19,teal)
box(0,.04,-17,2.7,.1,4.4,'342e28',false)
for(let z of [0]){
 box(0,.35,z,4,.7,3,wood);box(0,.72,z,3.8,.06,2.8,'bfaa7b',false)
 for(let j of [-1,1]){
 box(1.7*j,1.5,z,.14,3,.18,red)
 box(0,.49,z+4*j,3,.18,.64,teal)
 box(0,.85,z+4.3*j,3,.64,.12,wood)
 }
 box(0,3,z,3.6,.15,.22,teal)
 for(let j=-1;j<=1;j+=2)box(.42*j,2,z,.05,2,.05,dark,false)
 box(0,1,z,1,.12,.48,red,false)
}
end()
for(let s of [-1,1]){
 const X=u=>s*(18+u), accent=s<0?teal:red
 for(let [z,f] of [[-4*s,1],[4*s,3]]){
 let flag=node('Flag'+serial++,'Marker3D','Flags',[X(-4),f*3,z])
 for(let dz of [-1,1])node('Backup'+serial++,'Marker3D',flag,[4*s,0,dz])
 }
 for(let f=0;f<=5;f++){
 begin((s<0?'West':'East')+f)
 if(f<5 && f%2===0)for(let z of [-19,0,19])pendant([X(0),f*3+2.44,z],f*3+2.8)
 let Y=f*3
 function B(u,y,z,...args){box(X(u),Y+y,z,...args)}
 if(f){
 B(-3.5,-.1,0,9,.2,48,grey)
 for(let [z,w] of [[0,20],[-19,10],[19,10]])B(4.5,-.1,z,7,.2,w,grey)
 }
 for(let z of [-24,24]){
 const nearEnd = z===24*s
 const endWindow = nearEnd ? [1,3,4].includes(f) : [2,3].includes(f)
 if(endWindow){
 const u = !nearEnd || f===4 ? -4 : 4
 const width = 1.84
 const left=u-width/2, right=u+width/2
 B((-8+left)/2,1.5,z,left+8,3,.25,grey)
 B((8+right)/2,1.5,z,8-right,3,.25,grey)
 B(u,.52,z,width,1.04,.25,grey)
 B(u,2.63,z,width,.74,.25,grey)
 B(u,1.04,z,width+.16,.06,.36,cream,false)
 B(u,1.65,z,.045,1.22,.12,cream,false)
 node('EndPane'+serial++,'MeshInstance3D','Glass',[X(u),Y+1.655,z],'cast_shadow = 0\nmesh = '+res('BoxMesh','size = Vector3(1.84,1.23,0.04)\nmaterial = '+mat('aab9c750')))
 }else B(0,f===5?.45:1.5,z,16,f===5?.9:3,.25,grey)
 }
 if(f===5){
 for(let u of [-8,8])B(u,.42,0,.25,.84,48,grey)
 for(let z of [-19,-6,6,19]){B(-3,1,z,3.4,2,2,grey);B(-3,2,z,3.65,.18,2.3,dark)}
 B(.2,1.15,18*s,3.2,2.3,.22,grey)
 B(1.7,1.15,19*s,.25,2.3,2,grey)
 end();continue
 }
 for(let u of [-8,8]){
 for(let z of [-16,0,16])B(u+Math.sign(u)*.21,1.5,z,.17,3,.18,'666360',false)
 B(u+Math.sign(u)*.15,2.94,0,.08,.065,48,'605e57',false)
 for(let z=-22;z<=22;z+=4){
 const door=!f&&Math.abs(z)===6
 for(let j of [-1,1])B(u,1.5,z+j*1.62,.28,3,.76,grey)
 B(u,2.61,z,.28,.78,2.48,grey)
 if(u<0&&f&&[ -18,-2,14 ].includes(z)){
 B(-8.88,-.08,z,1.9,.16,3.6,grey)
 B(-8.88,2.75,z,1.9,.15,3.6,grey)
 for(let j of [-1,1])B(-8.88,1.35,z+j*1.74,1.9,2.7,.12,grey)
 B(-9.75,.48,z,.13,.96,3.48,accent)
 for(let j of [-1,0,1])B(-9.75,1.82,z+j*.96,.14,1.72,.055,cream,false)
 const violet = (s<0 && f===2 && z===-2) || (s>0 && f===3 && z===14)
 if(violet || (f===1 && z===-18*s))pendant([X(-8.66),Y+2.1,z-0.34],Y+2.68,violet)
 const balconyMesh = res('BoxMesh','size = Vector3(0.04,1.72,3.42)\nmaterial = '+mat('aab9c763'))
 node('Balcony'+serial++,'MeshInstance3D','Glass',[X(-9.75),Y+1.82,z],'cast_shadow = 0\nmesh = '+balconyMesh)
 continue
 }
 B(u+Math.sign(u)*.15,1.5,z+1.3,.04,3,.05,'414342',false)
 if(door){B(u+Math.sign(u)*.86,2.4,z,1.9,.18,3.1,accent);continue}
 B(u,.36,z,.28,.72,2.48,grey)
 B(u,.71,z,.44,.07,2.58,cream,false)
 B(u,1.47,z+.62,.09,1.5,.06,cream,false)
 const violet = u>0 && ((s<0 && f===3 && z===6) || (s>0 && f===2 && z===-10))
 const warm = (u===-8 && f===1 && z===6*s) || (u===8 && f===3 && z===-14*s)
 if(violet || warm)pendant([X(u-Math.sign(u)*1.17),Y+2.05,z+0.25],Y+2.78,violet)
 const paneMesh = res('BoxMesh','size = Vector3(0.04,1.5,2.48)\nmaterial = '+mat('aab9c750'))
 node('Pane'+serial++,'MeshInstance3D','Glass',[X(u),Y+1.47,z],'cast_shadow = 0\nmesh = '+paneMesh)

 }
 }
 for(let z of [-12,12]){
 B(6.5,1.4,z,3,.2,4,grey)
 for(let j of [-1,1]){
 let a=j<0?1:5,b=j<0?5:1,h=j<0?0:1.5
 let path=node('Flight'+serial++,'Marker3D','Stairs',[X(a),Y+h,z+j],'metadata/width = 2.0')
 node('End','Marker3D',path,[s*(b-a),1.5,0])
 for(let i=0;i<9;i++)B(a+(b-a)*(i+.5)/9,h+(i+1)/6-.1,z+j,4/9,.2,1.98,grey)
 B(4.5,1.5,z+j*2,7,3,.16,accent)
 }
 B(3,1.49,z,.13,2.98,.12,dark)
 for(let k=0;k<8;k++){
 B(1.3+k*.48,.6+k*.18,z,.045,1.12,.06,dark,false)
 B(1.3+k*.48,1.15+k*.18,z,.49,.08,.09,wood,false)
 }
 // Painted lower strip and mailboxes on the stairwell side.
 for(let j of [-1,1])B(4.5,.57,z+j*1.91,7,1.14,.03,'456053',false)
 if(!f)for(let k=0;k<6;k++)B(1.58+k*.36,1.12,z-2.13,.32,.28,.12,'77796c',false)
 }
 // Offset cross walls break up the long centre corridor.
 if(f>0&&f!=2)for(let z of (f%2?[-8,2,16]:[-16,-3,8])){
 let side=(z<0?-1:1)*s
 B(side*1.04,1.18,z,.91,2.36,.27,wood)
 for(let k=0;k<4;k++)B(side*1.04,.28+k*.52,z+.15,.77,.43,.08,'5e473b',false)
 }
 for(let z of [-16,-8,0,8,16]){
 B(-5,1.5,z,6.85,3,.18,cream)
 if(Math.abs(z)!==8)B(4.85,1.5,z,6.6,3,.18,cream)
 }
 for(let z of [-20,-12,-4,4,12,20]){
 const flip=((f+z/8+s)>2)?1:-1
 for(let j of [-1,1]){
 if(j===1&&Math.abs(z)===12)continue
 if(f===0&&Math.abs(z)===4)continue
 B(j*1.6,1.5,z+flip, .18,3,6,accent)
 B(j*1.6,2.65,z-flip*3,.18,.7,2,accent)
 const variant=(f+(z+20)/8+(s+1)+j+1)%3
 B(j*4.6,.013,z,3.4,.025,3.1,variant===0?'786557':variant===1?'845442':'767569',false)
 if(f>0&&variant===1&&j>0){
 B(j*5,1.5,z-flip*.75,3,3,.16,cream)
 B(j*5,1.65,z-flip*.75+.1,2.3,1.4,.05,'804137',false)
 for(let k=-2;k<=2;k++)B(j*5+k*.4,1.65,z-flip*.75+.14,.14,.89,.03,'b48863',false)
 }
 if(variant===0){
 for(let k=0;k<4;k++)B(j*(4+k*.54),1.18,z+flip*3,.32,.5,.36,k%2?teal:red,false)
 B(j*2.6,1.42,z+flip*2.43,1.22,.04,.06,dark,false)
 B(j*5,.44,z+flip*2.9,3.3,.88,1.1,wood)
 B(j*5,.9,z+flip*2.9,3.45,.09,1.15,cream,false)
 B(j*2.6,1,z+flip*3,1.2,2,1.1,'d3d4c9')
 }else if(variant===1){
 B(j*4,.32,z+flip*1.9,3,.64,1.4,'565b4a')
 B(j*4,.85,z+flip*2.5,3,.56,.27,'565b4a')
 B(j*6.9,1.1,z-flip*3,1.65,2.2,1.5,wood)
 }else{
 B(j*4.4,.42,z+flip*2,4,.84,.85,wood)
 B(j*4.4,1.29,z+flip*2,1.65,.9,.42,dark)
 B(j*4.4,1.29,z+flip*1.77,1.4,.68,.06,'58646a',false)
 for(let k=0;k<5;k++)B(j*(3.25+k*.11),1.12,z+flip*2,.09,.55,.31,k%2?red:teal,false)
 B(j*6.9,.5,z-flip*2,1.7,1,1.4,accent)
 }
 }
 }
 end()
 }
}
for(let s of [-1,1]){
 const roof=node('Roof'+(s+1),'Marker3D','Flags',[18*s,15,16*s])
 for(let dz of [-1,1])node('RoofSpawn'+serial++,'Marker3D',roof,[0,0,3.8*s+dz*.65])
}
for(let s of [-1,1]){
 const street=node('Service'+(s+1),'Marker3D','Flags',[29*s,0,-23*s])
 for(let dz of [-1,1])node('Yard'+serial++,'Marker3D',street,[5*s,0,dz])
}
fs.writeFileSync('src/shared/scenes/maps/district.tscn','[gd_scene format=3]\n\n[ext_resource type="Shader" path="res://src/shared/maps/weather.gdshader" id="weather"]\n\n'+resources+nodes.trimEnd()+'\n')
