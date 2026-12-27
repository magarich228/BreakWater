// Build the three original, editable weapon scenes used by the armory.
const fs = require('fs')
const steel = [0.19,0.22,0.24], dark = [0.106,0.128,0.14], edge = [0.29,0.33,0.34]
const polymer = [0.15,0.155,0.14], magazine = [0.24,0.215,0.16], glow = [0.69,0.77,0.70]
const v = values => 'Vector3('+values.join(', ')+')'
function build(name, layout, magAt, chargeAt, topLoad=false) {
 let resources='', nodes='', count=0
 const materials = new Map(), meshes = new Map()
 function resource(kind, id, fields) {
  resources += '[sub_resource type="'+kind+'" id="'+id+'"]\n'+fields+'\n\n'
  return 'SubResource("'+id+'")'
 }
 function node(id,type,parent,fields=''){
  nodes += '[node name="'+id+'" type="'+type+'"'+(parent?' parent="'+parent+'"':'')+']\n'+fields+'\n\n'
 }
 function piece(kind,desc,pos,color,rot=[0,0,0],parent='.',name='') {
  const colorKey=color.join(',')
  if(!materials.has(colorKey))materials.set(colorKey,resource('StandardMaterial3D','Material'+materials.size,
   'albedo_color = Color('+color.join(',')+',1)\nroughness = 0.57'))
  const key=kind+desc+colorKey
  if(!meshes.has(key))meshes.set(key,resource(kind,'Shape'+meshes.size,desc+'\nmaterial = '+materials.get(colorKey)))
  node(name || 'Part'+(++count),'MeshInstance3D',parent,
   'position = '+v(pos)+'\nrotation = '+v(rot)+'\nmesh = '+meshes.get(key))
 }
 function box(dim,pos,color,rot,parent,name){piece('BoxMesh','size = '+v(dim),pos,color,rot,parent,name)}
 function tube(radius,length,pos,color,parent,rotation=[Math.PI/2,0,0]){
  piece('CylinderMesh','top_radius = '+radius+'\nbottom_radius = '+radius+'\nheight = '+length+'\nradial_segments = 12',pos,color,rotation,parent)
 }
 function arc(center,yr,zr,from,to,color){
  let last
  for(let i=0;i<=12;i++){
   const a=from+(to-from)*i/12, p=[0,center[0]+Math.cos(a)*yr,center[1]+Math.sin(a)*zr]
   if(last){
    const y=p[1]-last[1],z=p[2]-last[2]
    box([0.055,Math.hypot(y,z)+0.011,0.027],[0,(p[1]+last[1])/2,(p[2]+last[2])/2],color,[Math.atan2(z,y),0,0])
   }
   last=p
  }
 }
 node(name,'Node3D','')
 node('ReloadPart','Node3D','.','position = '+v(magAt))
 node('ChargingPart','Node3D','.','position = '+v(chargeAt))
 layout(box,tube,arc,node)
 function track(path,times,points,index){
  const k='tracks/'+index+'/'
  return k+'type = "value"\n'+k+'imported = false\n'+k+'enabled = true\n'+k+'path = NodePath("'+path+'")\n'+k+'interp = 1\n'+k+'loop_wrap = true\n'+k+'keys = {\n'+
   '"times": PackedFloat32Array('+times+'),\n"transitions": PackedFloat32Array('+times.map(()=>1)+'),\n"update": 0,\n"values": ['+points.map(v).join(', ')+']\n}'
 }
 function offset(pos,delta){return pos.map((value,i)=>value+delta[i])}
 const pulled = offset(chargeAt,[0,0,0.04])
 const out = offset(magAt,topLoad?[-0.09,0.17,0.06]:[-0.035,-0.23,0.016])
 const rotate = topLoad?[0.25,0,-0.63]:[0.29,0,-0.13]
 const zero = [0,0,0]
 const reload = resource('Animation','Reload','length = 1.0\n'+track('ReloadPart:position',[0,0.15,0.38,0.56,0.82,1],[magAt,magAt,out,out,magAt,magAt],0)+'\n'+
  track('ReloadPart:rotation',[0,0.15,0.38,0.56,0.82,1],[zero,zero,rotate,rotate,zero,zero],1)+'\n'+
  track('ChargingPart:position',[0,0.83,0.92,1],[chargeAt,chargeAt,pulled,chargeAt],2))
 const cycle=resource('Animation','Cycle','length = 1.0\n'+track('ChargingPart:position',[0,0.2,0.65,1],[chargeAt,pulled,chargeAt,chargeAt],0))
 const library=resource('AnimationLibrary','Actions','_data = {\n&"cycle": '+cycle+',\n&"reload": '+reload+',\n&"reload_empty": '+reload+'\n}')
 node('AnimationPlayer','AnimationPlayer','.','libraries/ = '+library)
 fs.writeFileSync('src/shared/scenes/weapons/'+name+'.tscn','[gd_scene format=3]\n\n'+resources+nodes.trimEnd()+'\n')
}
build('tec9',(box,tube,arc,node)=>{
 box([0.055,0.048,0.198],[0,-0.011,-0.028],steel)
 tube(0.028,0.211,[0,0.018,-0.033],steel)
 tube(0.028,0.146,[0,0.017,-0.153],edge)
 tube(0.017,0.044,[0,0.014,-0.213],dark)
 tube(0.008,0.001,[0,0.014,-0.235],[0.021,0.022,0.02])
 for(let i=0;i<5;i++)for(let side of [-1,1])tube(0.0065,0.003,[side*0.026,0.023,-0.105-i*0.022],dark,'.',[0,0,Math.PI/2])
 box([0.045,0.117,0.047],[0,-0.082,0.066],dark,[0.29,0,0])
 box([0.047,0.047,0.061],[0,-0.04,-0.053],steel)
 arc([-0.052,0.022],0.033,0.035,Math.PI/2,Math.PI*1.52,steel)
 box([0.033,0.135,0.043],[0,-0.032,0],dark,[0.05,0,0],'ReloadPart')
 box([0.042,0.008,0.049],[0,-0.101,0],edge,[0,0,0],'ReloadPart')
 box([0.021,0.017,0.018],[0,0,0],dark,[0,0,0],'ChargingPart')
 box([0.038,0.018,0.022],[0,0.050,0.044],steel)
 box([0.023,0.017,0.018],[0,0.048,-0.165],steel)
 const sightHeight = 0.077
 const rearPostHeight = 0.025
 const frontPostHeight = 0.026
 for(let side of [-1,1]){
  box([0.009,rearPostHeight,0.016],[side*0.014,sightHeight-rearPostHeight/2,0.044],dark,
   [0,0,0],'.',side<0?'RearSightLeft':'RearSightRight')
 }
 box([0.008,frontPostHeight,0.012],[0,sightHeight-frontPostHeight/2,-0.165],glow,[0,0,0],'.','FrontSight')
 node('SightLine','Marker3D','.','position = '+v([0,sightHeight,0]))
},[0,-0.075,-0.052],[0.031,0.023,-0.025])
build('p90',(box,tube,arc)=>{
 box([0.085,0.068,0.51],[0,0.006,-0.09],polymer)
 box([0.086,0.118,0.106],[0,-0.038,0.118],polymer,[0.10,0,0])
 box([0.095,0.122,0.027],[0,-0.037,0.179],dark)
 for(let side of [-1,1]){
  box([0.006,0.021,0.208],[side*0.044,-0.014,-0.110],dark)
  box([0.006,0.011,0.102],[side*0.044,0.019,0.084],steel)
 }
 arc([-0.045,-0.052],0.088,0.076,Math.PI/2,Math.PI*1.48,polymer)
 arc([-0.044,-0.223],0.077,0.067,Math.PI/2,Math.PI*1.52,polymer)
 box([0.058,0.118,0.035],[0,-0.046,-0.294],polymer)
 tube(0.022,0.103,[0,0.023,-0.382],steel)
 tube(0.01,0.001,[0,0.023,-0.435],[0.015,0.016,0.015])
 box([0.062,0.022,0.38],[0,0,0],magazine,[0,0,0],'ReloadPart')
 for(let i=0;i<9;i++)box([0.006,0.007,0.022],[-0.027,0.011,-0.121+i*0.024],edge,[0,0,0],'ReloadPart')
 box([0.024,0.022,0.016],[0,0,0],steel,[0,0,0],'ChargingPart')
 box([0.048,0.014,0.164],[0,0.082,-0.248],dark)
 box([0.048,0.038,0.024],[0,0.062,-0.31],steel)
 box([0.047,0.038,0.024],[0,0.062,-0.171],steel)
 for(let side of [-1,1])box([0.011,0.018,0.02],[0.015*side,0.098,-0.18],edge)
 box([0.007,0.02,0.011],[0,0.095,-0.327],glow)
},[0,0.053,-0.07],[0.047,0.043,-0.26],true)
build('mac10',(box,tube,arc)=>{
 box([0.068,0.075,0.268],[0,0.006,-0.036],steel)
 box([0.058,0.017,0.249],[0,0.046,-0.036],edge)
 box([0.045,0.113,0.059],[0,-0.066,0.005],dark,[0.13,0,0])
 arc([-0.043,-0.059],0.041,0.049,Math.PI/2,Math.PI*1.5,steel)
 tube(0.017,0.046,[0,0.013,-0.178],dark)
 tube(0.0075,0.001,[0,0.013,-0.202],[0.018,0.018,0.018])
 box([0.049,0.013,0.011],[0,-0.014,0.175],dark)
 for(let side of [-1,1]){
  box([0.008,0.041,0.011],[side*0.022,-0.031,0.175],dark)
  for(let i=0;i<5;i++)box([0.003,0.019,0.005],[side*0.035,0.024,0.02+i*0.009],dark)
 }
 box([0.049,0.009,0.011],[0,-0.054,0.175],dark)
 box([0.028,0.105,0.042],[0,-0.038,0],steel,[0.05,0,0],'ReloadPart')
 box([0.037,0.008,0.049],[0,-0.094,0],edge,[0,0,0],'ReloadPart')
 box([0.021,0.016,0.021],[0,0,0],dark,[0,0,0],'ChargingPart')
 for(let side of [-1,1]){
  box([0.007,0.009,0.169],[side*0.022,-0.014,0.089],dark)
  box([0.008,0.025,0.013],[side*0.012,0.059,0.07],dark)
 }
 box([0.006,0.023,0.011],[0,0.064,-0.128],glow)
},[0,-0.107,0.009],[0,0.057,-0.074])
