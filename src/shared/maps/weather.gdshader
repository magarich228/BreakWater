shader_type spatial;
uniform vec4 tint : source_color;
varying vec3 world;
varying vec3 face;
void vertex(){
 world=(MODEL_MATRIX*vec4(VERTEX,1.)).xyz;
 face=normalize(mat3(MODEL_MATRIX)*NORMAL);
}
float hash(vec2 p){
 vec3 v=fract(p.xyx*vec3(.1031,.103,.0973));
 v+=dot(v,v.yzx+33.33);
 return fract((v.x+v.y)*v.z);
}
float noise(vec2 p){
 vec2 a=floor(p),u=fract(p);
 u=u*u*(3.-2.*u);
 return mix(mix(hash(a),hash(a+vec2(1,0)),u.x),mix(hash(a+vec2(0,1)),hash(a+1.),u.x),u.y);
}
void fragment(){
 vec2 uv=abs(face.y)>.5?world.xz:vec2(world.x+world.z,world.y);
 float stain=noise(uv*1.6)*.77+hash(floor(uv*28.))*.23;
 float drip=hash(floor(uv*vec2(11.,.7)));
 vec3 base=tint.rgb*(.43+.75*stain+.18*drip);
 bool outside=abs(world.x)<9.99 || abs(world.x)>26.0 || abs(world.z)>23.95 || world.y>=14.98;
 if(outside){
  float grime=smoothstep(.48,.91,stain*.56+drip*.44+max(0.,.26-world.y*.25));
  base=mix(base,vec3(.093,.056,.039),grime*.72);
  if(face.y>.8){
   float snow=stain+.14;
   if(world.y<.09 && (abs(abs(world.x)-6.)<3. || abs(abs(world.x)-31.)<3.)){
    snow-=.18;
    snow-=.18*step(.81,cos(world.x*3.9+sin(world.z*.43)));
   }
   base=mix(base,vec3(.7,.74,.79)*(.73+.38*stain),smoothstep(.41,.69,snow));
  }
 }
 ALBEDO=base;
 ROUGHNESS=.89;
 if(tint.r>.75 && tint.b>.95 && tint.g<.35) EMISSION=vec3(.62,.085,1.1);
 if(tint.r>.99 && tint.b<.2) EMISSION=vec3(3.,1.4,.42);
}