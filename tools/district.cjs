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
const mat=c=>res('StandardMaterial3D','albedo_color = Color('+c.match(/../g).map(x=>parseInt(x,16)/255)+ (c.length===6?',1)':')\ntransparency = 1\ncull_mode = 2'))
let group, batches
function begin(n){group=node(n,'StaticBody3D','.',[0,0,0],'collision_layer = 2');batches={}}
function end(){
 for(let [color,items] of Object.entries(batches)){
 const mesh=res('BoxMesh','material = '+mat(color))
 const mm=res('MultiMesh','transform_format = 1\nmesh = '+mesh+'\ninstance_count = '+items.length+'\nbuffer = PackedFloat32Array('+items+')')
 node('Finish'+color,'MultiMeshInstance3D',group,[0,0,0],'multimesh = '+mm)
 }
}
function box(x,y,z,w,h,d,c,solid=true){
 if(solid)node('Solid'+serial++,'CollisionShape3D',group,[x,y,z],'shape = '+res('BoxShape3D','size = Vector3('+[w,h,d]+')'))
 ;(batches[c]??=[]).push([w,0,0,x,0,h,0,y,0,0,d,z])
}
const grey='929087', dark='393d40', wood='875f46', cream='d2c8a9', teal='487577', red='9e4832'
begin('District')
box(0,-.25,0,88,.5,88,'797460')
for(let s of [-1,1]){
 box(44*s,1.6,0,.4,3.2,88,grey)
 box(0,1.6,44*s,88,3.2,.4,grey)
 let home=node('Base'+(s+1),'Marker3D','Spawns',[0,0,-s*38])
 for(let x=-30;x<=30;x+=4)for(let z of [37,40])node('Spawn'+serial++,'Marker3D',home,[x,0,-s*(z-38)])
 for(let x of [-25,-8,8,25]){box(x,1.45,s*33,11,2.9,5,s>0?teal:red);box(x,3,s*33,11.4,.22,5.4,dark)}
 for(let x of [6,31]){
 box(x*s,.012,0,6,.024,65,'494748',false)
 for(let i=0;i<42;i++)box(x*s+Math.sin(i*53)*2,.03,i*1.5-31,.25+(i%5)*.24,.014,.28+i%3*.23,i%3?dark:'605b52',false)
 for(let z of [-25,-16,-6,9,21]){
 let a=x*s+(z%3)*.65,b=z+s*2,c=[teal,cream,red,'344154'][Math.abs(z)%4]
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
 for(let [z,f] of [[-5*s,1],[6*s,3]]){
 let flag=node('Flag'+serial++,'Marker3D','Flags',[X(-4),f*3,z])
 for(let dz of [-1,1])node('Backup'+serial++,'Marker3D',flag,[4*s,0,dz])
 }
 for(let f=0;f<=5;f++){
 begin((s<0?'West':'East')+f)
 let Y=f*3
 function B(u,y,z,...args){box(X(u),Y+y,z,...args)}
 if(f){
 B(-3.5,-.1,0,9,.2,48,grey)
 for(let [z,w] of [[0,20],[-19,10],[19,10]])B(4.5,-.1,z,7,.2,w,grey)
 }
 for(let z of [-24,24])B(0,f===5?.45:1.5,z,16,f===5?.9:3,.25,grey)
 if(f===5){
 for(let u of [-8,8])B(u,.42,0,.25,.84,48,grey)
 for(let z of [-19,-6,6,19]){B(-3,1,z,3.4,2,2,grey);B(-3,2,z,3.65,.18,2.3,dark)}
 end();continue
 }
 for(let u of [-8,8]){
 for(let z of [-16,0,16])B(u+Math.sign(u)*.21,1.5,z,.17,3,.18,'666360',false)
 B(u+Math.sign(u)*.15,2.94,0,.08,.065,48,'605e57',false)
 for(let z=-22;z<=22;z+=4){
 const door=!f&&Math.abs(z)===6
 for(let j of [-1,1])B(u,1.5,z+j*1.62,.28,3,.76,grey)
 B(u,2.61,z,.28,.78,2.48,cream)
 if(door){B(u+Math.sign(u)*.86,2.4,z,1.9,.18,3.1,accent);continue}
 B(u,.36,z,.28,.72,2.48,accent)
 B(u,.71,z,.44,.07,2.58,cream,false)
 B(u,1.47,z+.62,.09,1.5,.06,cream,false)
 node('Pane'+serial++,'MeshInstance3D','Glass',[X(u),Y+1.47,z],'cast_shadow = 0\nmesh = '+res('BoxMesh','size = Vector3(0.04,1.5,2.48)\nmaterial = '+mat('76b0c844')))
 if(u<0&&f&&((z+22)/4+f)%3===0){B(-8.75,-.08,z,1.5,.16,3.5,grey);B(-9.45,.42,z,.14,.84,3.5,accent)}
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
 if(!f)for(let k=0;k<6;k++)B(1.8,1.3,z-2.36+k*.38,.24,.31,.32,'77796c',false)
 }
 for(let z of [-16,-8,0,8,16]){
 B(-5,1.5,z,6,3,.16,cream)
 if(Math.abs(z)!==8)B(5,1.5,z,6,3,.16,cream)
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
 if(variant===0){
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
 B(j*6.9,.5,z-flip*2,1.7,1,1.4,accent)
 }
 }
 }
 end()
 }
}
fs.writeFileSync('src/shared/scenes/maps/district.tscn','[gd_scene format=3]\n\n'+resources+nodes.trimEnd()+'\n')
