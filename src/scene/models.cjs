// Build the meshes once with the vendored Three.js. The application consumes
// only vertex/index buffers, instance transforms and GLSL, with no browser.
globalThis.window = {};
require('../web/three.bundle.min.js');
const T = window.THREE;

function models() {
  const H = 2.65, W = 0.82;
  const columns = [0x34d399, 0x68b5ff].map((tint, i) => ({
    group: new T.Group(), tint, level: i
  }));
  const [memory, disk] = columns;
  memory.group.name = "Memory";
  disk.group.name = "Disk";
  const modes = {};
  for (const name of ["overview","cleanup","duplicates","files","apps","startup","privacy","health"])
    modes[name] = {root: new T.Group()};
  modes.overview.root.add(memory.group,disk.group);
  const backdrop = new T.Scene();
  // Materials use display-space colours throughout, including the mirror pass.
  const common = `
    uniform float clockTime, level, scan;
    uniform vec3 tint;
    const float height = 2.65;
    float bell(float x) { return exp(-x*x); }
  `;
  function layer(c, geometry, order, vertex, fragment, side = T.FrontSide) {
    const material = new T.ShaderMaterial({
      userData:{column:c.level, tint:c.tint},
      vertexShader:common + vertex, fragmentShader:common + fragment,
      transparent:true, depthWrite:false, side
    });
    const mesh = new T.Mesh(geometry, material);
    mesh.renderOrder = order;
    c.group.add(mesh);
    return mesh;
  }

  // The virtual floor and the orthographic camera share the same world units.
  // Blur increases with distance from each contact line via the mirror mip chain.
  backdrop.add(new T.Mesh(new T.PlaneGeometry(2,2), new T.ShaderMaterial({
    depthTest:false, depthWrite:false,
    vertexShader:`
      varying vec2 vUv;
      void main() { vUv=uv; gl_Position=vec4(position.xy,0.,1.); }
    `,
    fragmentShader:`
      varying vec2 vUv;
      uniform sampler2D reflection;
      uniform vec2 span,a,b;
      uniform float pitch,yaw,pixel;
      void main() {
        vec2 p=(vUv-.5)*span;
        vec2 pa=p-a, pb=p-b;
        float y=p.y+1.06*cos(pitch);
        vec2 floorPos=vec2(p.x,-y/sin(pitch));
        float s=sin(yaw), c=cos(yaw);
        vec2 grid=mat2(c,s,-s,c)*floorPos/.65;
        vec2 footprint=(abs(vec2(c,s))+abs(vec2(s,c))/sin(pitch))*pixel/.65;
        vec2 dist=abs(fract(grid-.5)-.5)/footprint;
        float line=1.-smoothstep(.0,1.,min(dist.x,dist.y));
        float ground=exp(-y*y*2.6-p.x*p.x*.18);
        float depth=max(0.,-mix(pa.y,pb.y,smoothstep(-.6,.6,p.x)));
        vec3 soft=texture2D(reflection,vUv,.45+depth*4.).rgb;
        vec3 rgb=vec3(.085,.085,.094)*ground+vec3(.16)*line*ground;
        rgb+=soft*.48*exp(-depth*2.65);
        vec2 edge=min(vUv,1.-vUv);
        float fade=smoothstep(0.,.14,edge.y)*smoothstep(0.,.13,edge.x);
        gl_FragColor=vec4(rgb,clamp(ground*.47+length(rgb)*.42,0.,1.))*fade;
      }
    `
  })));

  const glassVertex = `
    varying vec3 local, n;
    void main(){
      local=position;
      n=normalMatrix*normal;
      gl_Position=projectionMatrix*modelViewMatrix*vec4(position,1.);
    }
  `;
  const box = new T.BoxGeometry(W,H,W);
  for (const c of columns) {
    // Smoked rear wall behind the emitters. The front panes remain translucent.
    layer(c,box,1,glassVertex,`
      varying vec3 local,n;
      void main(){
        float y=local.y/height+.5;
        float halo=bell((y-level)*5.)*smoothstep(0.,.08,level);
        vec3 col=vec3(.063,.063,.072)+tint*(.009+.015*abs(n.x)+.09*halo);
        gl_FragColor=vec4(col,.77);
      }
    `,T.BackSide).position.y=H/2;

    layer(c,box,5,glassVertex,`
      varying vec3 local,n;
      uniform float pixel;
      void main(){
        float y=local.y/height+.5;
        float face=step(.72,abs(n.y));
        vec2 q=mix(vec2((local.x+local.z)/.82,local.y),local.xz/.82,face);
        float dx=.41-min(abs(local.x),abs(local.z));
        float edge=mix(min(dx,1.325-abs(local.y)),.41-max(abs(local.x),abs(local.z)),face);
        float fres=pow(max(0.,1.-abs(n.z)),2.);
        float rim=1.-smoothstep(.0,max(.008,pixel*1.15/max(.24,abs(n.z))),edge);
        float inner=bell((edge-.022)/.009);
        float gleam=.33+.67*bell((y-.91)*4.);
        float scatter=bell((y-level)*7.)*smoothstep(0.,.06,level);
        float sweep=bell((q.x+.15*q.y+.16)*4.);
        vec3 sky=mix(tint,vec3(.957,.957,.961),.83);
        vec3 col=vec3(.067,.067,.075)+tint*(.04+.22*scatter+.18*fres);
        col+=sky*(.12*sweep+.15*fres);
        float alpha=.13+.23*fres+.10*sweep;
        if(face>.5){
          float grain=fract(sin(dot(floor(gl_FragCoord.xy),vec2(12.9898,78.233)))*4375.54);
          col=vec3(.09,.09,.103)+tint*(.03+.07*sweep+.03*q.y)+sky*(.07+.032*grain);
          alpha=.86;
        }
        // Bend the studio strip through the polished inner lip (IOR 1.52).
        vec3 lip=normalize(n+vec3(-sign(n.x)*inner*.46,.16*rim,0.));
        vec3 transmitted=refract(vec3(0.,0.,-1.),lip,1./1.52);
        float strip=bell((transmitted.x+.22+.12*q.y)*8.);
        float bevel=(rim*.52+inner*(.17+.36*strip))*gleam;
        float graduation=1.-smoothstep(0.,max(.003,pixel*.77),abs(fract(y*20.+.5)-.5)*height/20.);
        float mark=graduation*(1.-face)*step(.30,local.x)*step(.399,local.z);
        col+=sky*(bevel+.21*scatter*exp(-edge*18.)+.64*mark);
        alpha+=.46*mark;
        gl_FragColor=vec4(col,min(1.,alpha+bevel));
      }
    `).position.y=H/2;
  }

  // One batch of subpixel ribbons. Animate their tips in the vertex shader.
  const strands = new T.BufferGeometry();
  const positions = [], coords = [], seeds = [], indices = [];
  let seed = 9217;
  function random() {
    seed = (Math.imul(seed,1664525)+1013904223) >>> 0;
    return seed / 4294967296;
  }
  const count = 24;
  for (let z=0; z<count; z++) {
    for (let x=count-1; x>=0; x--) {
      const px=((x+random())/count-.5)*.763;
      const pz=((z+random())/count-.5)*.763;
      const phase=random()*6.283, length=.68+.36*random(), power=random();
      const start=positions.length/3;
      for (const [u,v] of [[-1,0],[1,0],[1,1],[-1,1]]) {
        positions.push(px,0,pz);
        coords.push(u,v);
        seeds.push(phase,length,power);
      }
      indices.push(start,start+1,start+2,start,start+2,start+3);
    }
  }
  strands.setAttribute("position",new T.Float32BufferAttribute(positions,3));
  strands.setAttribute("uv",new T.Float32BufferAttribute(coords,2));
  strands.setAttribute("seed",new T.Float32BufferAttribute(seeds,3));
  strands.setIndex(indices);
  const fibers = layer(memory,strands,3,`
    layout(location=3) in vec3 seed;
    varying vec2 st;
    varying float power, pulse;
    void main(){
      st=uv;
      power=seed.z;
      float wave=sin(clockTime*1.35+seed.x+position.x*3.);
      float h=min(2.58,level*2.57*(seed.y+.037*wave));
      pulse=fract(clockTime*.29+seed.x);
      vec3 p=position;
      p.y=.024+h*uv.y;
      vec4 view=modelViewMatrix*vec4(p,1.);
      view.x+=uv.x*(.008+.007*power);
      gl_Position=projectionMatrix*view;
    }
  `,`
    varying vec2 st;
    varying float power, pulse;
    void main(){
      float core=bell(2.45*st.x);
      float tip=bell((1.-st.y)*42.);
      float heat=exp(-st.y*3.8);
      float spark=bell((st.y-pulse)*23.)*(.27+scan*.53);
      float bright=power*power;
      vec3 col=mix(tint*.30,tint,bright);
      col+=vec3(.28,.65,.50)*(heat+spark+.66*tip+.28*core);
      col+=vec3(.47,.24,.42)*bright*(tip+heat);
      float alpha=(.075+core*.38)*(.37+.63*power)+tip*.26+spark*.21;
      gl_FragColor=vec4(col,alpha*smoothstep(.0,.025,level));
    }
  `,T.DoubleSide);
  fibers.material.forceSinglePass=true;
  fibers.frustumCulled=false;

  // A subdivided closed volume keeps the meniscus continuous around all four walls.
  const fluid=layer(disk,new T.BoxGeometry(.778,1,.778,22,1,22),3,`
    varying vec3 p, surfaceNormal, faceNormal;
    varying float fraction;
    void main(){
      fraction=position.y+.5;
      float h=level*2.57;
      float amp=min(1.,min(h*3.,(2.59-h)*6.));
      vec2 q=position.xz;
      vec3 phase=vec3(dot(q,vec2(6.,3.))+clockTime*1.32,
                      dot(q,vec2(-3.,8.))-clockTime*1.08,
                      dot(q,vec2(11.,-6.))+clockTime*1.83);
      vec3 weight=amp*vec3(.051,.034,.014);
      vec3 slope=cos(phase)*weight;
      float rise=dot(sin(phase),weight);
      p=position;
      p.y=.024+fraction*(h+rise);
      surfaceNormal=normalMatrix*normalize(vec3(-dot(slope,vec3(6.,-3.,11.)),
                                               1.,-dot(slope,vec3(3.,8.,-6.))));
      faceNormal=normalMatrix*normal;
      gl_Position=projectionMatrix*modelViewMatrix*vec4(p,1.);
    }
  `,`
    varying vec3 p, surfaceNormal, faceNormal;
    varying float fraction;
    void main(){
      vec3 n=normalize(surfaceNormal);
      vec3 ray=refract(vec3(0.,0.,-1.),n,.752);
      float fres=pow(1.-clamp(n.z,0.,1.),3.);
      float ripple=sin(8.*(p.x+p.z)+5.*ray.x+clockTime);
      float caustic=bell((ripple-.48)*4.);
      float milk=exp(-fraction*fraction*3.6);
      float edge=abs(faceNormal.x);
      vec3 col=mix(tint*.42,tint,bell((fraction-.39)*2.7));
      col=mix(col,vec3(.96,1.,1.),milk);
      col*=.96-.24*edge+.065*ripple;
      col+=vec3(.14,.27,.32)*(caustic*.44+bell((fraction-.86)*12.)*.42);
      col+=vec3(.55,.89,1.)*bell((1.-fraction)*53.)*.69;
      if(abs(faceNormal.y)>.72){
        float glint=pow(max(0.,dot(n,normalize(vec3(-.21,.84,.49)))),28.);
        col=mix(tint*.72,vec3(.72,.87,1.),.52+.44*ray.x+.24*ripple);
        col+=vec3(.56,.74,.89)*(glint+.56*fres+.15*caustic);
      }
      gl_FragColor=vec4(col,.96*smoothstep(0.,.016,level));
    }
  `);
  fluid.frustumCulled=false;


  // All finishes use display RGB. Small studio reflections replace environment maps.
  const white=0xf4f4f5,silver=0xa1a1aa,jade=0x34d399,ice=0x68b5ff,
        rose=0xf0647a,steel=0x515157;
  const tau=Math.PI*2,{sin,cos}=Math;
  const rgb=(n,k=1,out=new T.Color())=>out.setRGB((n>>16)*k/255,((n>>8)&255)*k/255,(n&255)*k/255);
  const cube=new T.BoxGeometry(), sphere=new T.SphereGeometry(1,40,24);
  const bead=new T.SphereGeometry(1,10,7);
  const hoop=new T.TorusGeometry(1,.007,6,128);
  const disc=new T.CylinderGeometry(1,1,1,96).rotateX(Math.PI/2);

  // Orthographic view: model the two optical interfaces locally, without
  // sampling the framebuffer. All tints and highlights are in display RGB.
  function finish(surface,opacity,core=0){
    return new T.ShaderMaterial({
      transparent:true,depthWrite:false,
      userData:{opacity,core},
      vertexShader:`
        varying vec3 N,C,P;
        varying vec2 face;
        void main(){
          mat3 m=mat3(instanceMatrix);
          vec3 d=vec3(dot(m[0],m[0]),dot(m[1],m[1]),dot(m[2],m[2]));
          N=normalMatrix*m*(normal/d);
          C=instanceColor;
          P=position;
          face=uv;
          gl_Position=projectionMatrix*modelViewMatrix*instanceMatrix*vec4(position,1.);
        }`,
      fragmentShader:`
        varying vec3 N,C,P;
        varying vec2 face;
        uniform float opacity;
        uniform float core;
        const vec3 frost=vec3(.83,.93,1.);
        float line(float x,float width){
          return 1.-smoothstep(0.,width,abs(x));
        }
        void main(){
          vec3 n=normalize(N);
          float rim=1.-abs(n.z);
          float fresnel=rim*rim;
          float key=clamp(.54-.45*n.x+.56*n.y,0.,1.);
          vec3 c;
          float a=opacity;
          ${surface}
          gl_FragColor=vec4(min(c,vec3(1.)),min(a,1.));
        }`
    });
  }
  const lit=finish(`
    c=C*(.95+.18*key)+frost*.22*fresnel;
  `,.96);
  const gem=finish(`
    float flash=smoothstep(.78,.98,dot(n,vec3(-.38,.52,.765)));
    c=C*(.88+.28*key)+frost*(.52*flash+.56*fresnel+.16*rim);
    a+=.25*flash+.3*rim;
  `,.86);
  // Use view normals for the sphere so reflections stay in the studio
  // frame while the surrounding dial rotates.
  function globe(core){
    return finish(`
      vec2 q=n.xy;
      vec2 ray=refract(vec3(0.,0.,-1.),n,.68).xy;
      float r=length(q);
      float inner=line(r-.864,.044);
      float edge=smoothstep(.915,1.,r);
      float back=line(length(q+vec2(.045,-.068))-.825,.099);
      float focus=max(0.,.21+.52*q.x-.82*q.y);
      vec2 lamp=vec2(.84*q.x+.54*q.y,.54*q.x-.84*q.y);
      float glint=1.-smoothstep(.62,1.,length((lamp+vec2(.034,.69))*vec2(2.6,13.)));
      float veil=line(lamp.y+.57+.38*lamp.x*lamp.x,.23);
      float spark=line(length(q-vec2(-.48,.46)),.095);
      float d=length(ray+vec2(-.026,.033));
      float glow=(1.-smoothstep(.0,.28,d))*core;
      float seed=line(d,.087)*core;
      c=C*(.21+.31*rim+.83*glow+.77*back*focus+.42*inner)
        +frost*(.12*veil+.21*inner*key+.38*edge+.46*fresnel)
        +vec3(.95*glint+.83*spark+.39*seed+.46*back*focus*focus);
      a+=.42*edge+.28*inner+.36*glow+.24*back+.56*glint+.34*spark+.17*veil;
    `,.43,core);
  }
  const amberGlass=globe(1),darkGlass=globe(.48);
  // Bevels catch a narrow strip of cold light. The broader reflection
  // moves with the refracted view direction on the frosted faces.
  const glass=finish(`
    vec3 ray=refract(vec3(0.,0.,-1.),n,.67);
    float y=P.y-.39*P.x+.46*ray.x+.32*ray.y;
    float veil=line(y-.34,.39)+.56*line(y+.52,.19);
    float bevel=smoothstep(.07,.42,rim);
    float shine=bevel*(.24+.73*key)+.35*fresnel;
    float light=max(C.r,max(C.g,C.b));
    // Sector UVs encode the distance across each annulus.
    float pool=line(face.x-.47,.53)*step(1.5,face.y);
    float lip=line(face.x-.94,.11)*step(1.5,face.y);
    c=C*(.49+.29*veil+.42*pool+.23*key)
      +frost*(.035+.17*veil+shine+.15*line(y-.52,.029)+.45*lip);
    a+=.14*light+.14*veil+.38*bevel+.14*pool*light+.26*lip;
  `,.27);
  const temp=new T.Object3D(), color=new T.Color();
  // Batches are sized once. Payload changes only overwrite transforms and RGB.
  // Screen-facing falloff for tiny emitters. No full-frame bloom or blur buffers.
  const haloPlane=new T.PlaneGeometry(2,2);
  const haloMaterial=new T.ShaderMaterial({
    transparent:true,depthWrite:false,
    vertexShader:`
      varying vec2 coord;
      varying vec3 ink;
      void main(){
        coord=position.xy;ink=instanceColor;
        vec4 p=modelViewMatrix*instanceMatrix*vec4(0.,0.,0.,1.);
        p.xy+=coord*length(instanceMatrix[0].xyz)*3.1;
        gl_Position=projectionMatrix*p;
      }`,
    fragmentShader:`
      varying vec2 coord;
      varying vec3 ink;
      void main(){
        float k=max(0.,1.-dot(coord,coord));
        gl_FragColor=vec4(ink,k*k*k*.22);
      }`
  });
  function batch(parent,geometry,material,capacity,glow=false,channel="Static"){
    const mesh=new T.InstancedMesh(geometry,material,capacity);
    mesh.userData.channel=channel;
    mesh.setColorAt(0,color);
    parent.add(mesh);
    let halo;
    if(glow){
      halo=new T.InstancedMesh(haloPlane,haloMaterial,0);
      halo.instanceMatrix=mesh.instanceMatrix;
      halo.instanceColor=mesh.instanceColor;
      halo.userData.channel=channel;
      halo.renderOrder=3;
      parent.add(halo);
    }
    mesh.count=0;
    return {
      mesh,
      put(x,y,z,w,h,d,tint,rz=0,rx=0,ry=0,power=1){
        temp.position.set(x,y,z);
        temp.scale.set(w,h,d);
        temp.rotation.set(rx,ry,rz,"ZXY");
        temp.updateMatrix();
        const i=mesh.count++;
        if(halo)halo.count=mesh.count;
        mesh.setMatrixAt(i,temp.matrix);
        mesh.setColorAt(i,tint.isColor?tint:rgb(tint,power,color));
        if(i>=capacity)throw new Error("Instance buffer overflow");
      }
    };
  }
  function group(parent,x=0,y=0,z=0){
    const g=new T.Group();
    parent.add(g);g.position.set(x,y,z);
    return g;
  }
  // The front intake faces +Z, the board faces -X.
  const tower=group(modes.overview.root);
  tower.name="Tower";
  const chassis={group:tower,level:memory.level,tint:memory.tint};
  const shell=new T.BoxGeometry(1.12,2.34,1.52,12,24,16);
  // Project the outer row of each face onto a rounded .035-unit bevel.
  const {position:vertices,normal:normals}=shell.attributes;
  const limit=new T.Vector3(.525,1.135,.725);
  const lower=limit.clone().negate();
  const v=new T.Vector3(),inner=new T.Vector3();
  for(let i=0;i<vertices.count;i++){
    v.fromBufferAttribute(vertices,i);
    inner.copy(v).clamp(lower,limit);
    v.sub(inner).normalize();
    normals.setXYZ(i,v.x,v.y,v.z);
    v.multiplyScalar(.035).add(inner);
    vertices.setXYZ(i,v.x,v.y,v.z);
  }
  layer(chassis,shell,1,glassVertex,`
    varying vec3 local,n;
    void main(){
      gl_FragColor=vec4(vec3(.058,.082,.105)+.045*abs(n.x),.93);
    }
  `,T.BackSide).position.y=1.17;

  const board=batch(tower,cube,lit,32);
  board.mesh.renderOrder=2;
  board.put(0,.09,0,1.06,.16,1.46,0x202731);
  board.put(0,2.25,0,1.06,.09,1.46,0x303946);
  board.put(-.22,1.21,-.12,.09,1.91,1.1,0x131b24);
  board.put(-.34,1.46,-.24,.15,.59,.59,0x344453);
  board.put(-.35,.76,-.09,.26,.23,1.12,0x303844);
  board.put(-.49,.8,-.09,.012,.028,1.04,ice);
  for(let i=0;i<3;i++)board.put(-.33,1.45,.16+i*.09,.13,.73,.032,jade);
  for(let i=0;i<10;i++)board.put(0,2.301,-.59+i*.107,.69,.008,.043,0x10161d);

  const processor=layer(chassis,new T.PlaneGeometry(1.1,1.1),3,glassVertex,`
    varying vec3 local,n;
    void main(){
      float d=max(abs(local.x),abs(local.y));
      float pulse=.68+.32*sin(clockTime*3.);
      vec3 light=mix(tint,vec3(.41,.71,1.),.5-local.y);
      float glow=bell(d*3.)*pulse;
      float chip=1.-smoothstep(.14,.16,d);
      float trace=bell((d-.225)*65.);
      gl_FragColor=vec4(light*(.6+glow)+.42*chip, min(1.,glow+chip+trace));
    }
  `);
  processor.position.set(-.43,1.46,-.24);
  processor.rotation.y=-Math.PI/2;

  // Two rotating translucent impellers. Shade the swept blades, hub and
  // concentric rim together to keep each intake to one draw per pass.
  const intake=new T.PlaneGeometry(1.1,1.1);
  columns.forEach((c,i)=>{
    const fan=layer({...chassis,tint:c.tint},intake,4,glassVertex,`
      varying vec3 local,n;
      uniform float pixel;
      void main(){
        vec2 p=local.xy;
        float r=length(p);
        float aa=max(.009,pixel);
        float angle=atan(p.y,p.x+.00001);
        float blade=fract(angle*1.114085+r*r*2.9);
        float foil=smoothstep(.0,.12,blade)*(1.-smoothstep(.51,.62,blade));
        float edge=bell((blade-.49)*15.);
        float rotor=1.-smoothstep(.36,.36+aa,r);
        float hub=1.-smoothstep(.088,.088+aa,r);
        float ring=bell((r-.408)/max(.016,aa*.76));
        float glow=bell((r-.405)*12.);
        vec3 col=tint*(.24+.43*foil+.2*edge)+vec3(.11)*edge;
        col=mix(col,vec3(.16,.21,.26)+tint*bell((r-.075)*68.),hub);
        col+=tint*(.49*glow+.54*ring)+vec3(.42)*ring;
        gl_FragColor=vec4(col,min(1.,rotor*(.27+.51*foil+hub)+.64*glow+ring));
      }
    `);
    fan.position.set(0,1.7-i*1.06,.687);
    fan.name="Fan";
  });

  layer(chassis,shell,5,glassVertex,`
    varying vec3 local,n;
    uniform float pixel;
    void main(){
      vec3 d=vec3(.56,1.17,.76)-abs(local);
      float edge=min(max(d.x,d.y),max(min(d.x,d.y),d.z));
      float lip=bell((edge-.029)/max(.015,pixel));
      float strip=bell((local.x+local.z*.63+local.y*.22+.54)*4.);
      float grain=fract(sin(dot(floor(gl_FragCoord.xy),vec2(12.99,78.23)))*4375.5);
      float frost=.1+.19*strip+.09*(1.-abs(n.z))+.055*grain;
      vec3 sky=vec3(.78,.91,1.);
      vec3 col=sky*(frost+lip*(.39+.21*n.y+.12*local.y));
      gl_FragColor=vec4(col,min(1.,frost+.49*lip));
    }
  `).position.y=1.17;

  // A turned profile gives the dial a separate shoulder and polished chamfer.
  function sector(radius,width,angle){
    const path=new T.Shape();
    path.absarc(0,0,radius,0,angle,false);
    path.absarc(0,0,radius-width,angle,0,true);
    path.closePath();
    return new T.ExtrudeGeometry(path,{depth:.076,bevelSegments:1,bevelSize:.012,
      bevelThickness:.014,curveSegments:3});
  }
  const cyan=0x54edff, gold=0xffb456, mint=0x52ffbc, lilac=0xad97ff, navy=0x213753;
  // Solid parts write depth, so luminous details on the back disappear on rotation.
  const alloy=finish(`
    vec3 r=reflect(vec3(0.,0.,-1.),n);
    float x=.54*P.x-.87*P.y+.23*r.x+.21*r.y;
    float strip=line(x-.36,.17)+.45*line(x+.54,.075);
    float edge=line(x-.24,.013);
    float spec=pow(max(0.,dot(r,vec3(-.53,.8,.28))),12.);
    float grain=fract(sin(dot(floor(gl_FragCoord.xy),vec2(12.99,78.23)))*4375.);
    c=C*(.13+.51*key+.24*strip+.1*P.y)+frost*(.15*rim+.32*fresnel*key
      +.33*spec+.055*strip+.059*edge+.027*grain);
  `,1);
  alloy.transparent=false;
  alloy.depthWrite=true;
  const neon=finish(`
    c=C*(.86+.26*key)+frost*(.16+.42*fresnel);
  `,1);
  neon.transparent=false;
  neon.depthWrite=true;
  const tube=new T.TorusGeometry(1,.018,8,96);
  const ring=new T.TorusGeometry(1,.075,12,96);
  const tile=new T.Shape();
  tile.moveTo(-.42,-.46);
  tile.lineTo(.42,-.46);tile.lineTo(.46,-.42);tile.lineTo(.46,.42);
  tile.lineTo(.42,.46);tile.lineTo(-.42,.46);tile.lineTo(-.46,.42);
  tile.lineTo(-.46,-.42);tile.closePath();
  function solid(shape,depth=.16,bevel=.04){
    return new T.ExtrudeGeometry(shape,{depth,bevelSegments:2,bevelSize:bevel,
      bevelThickness:bevel,curveSegments:12}).translate(0,0,-depth/2);
  }
  const panel=solid(tile,.92);
  function part(g,geometry,material,tint,x,y,z,w,h=w,d=w){
    const b=batch(g,geometry,material,1);
    b.put(x,y,z,w,h,d,tint);
    return b.mesh;
  }
  function lamp(g,x,y,z,r,c){
    batch(g,bead,gem,1,true).put(x,y,z,r,r,r,c);
  }
  // Mirror the active model across the floor, in the same orthographic units
  // as the overview. Use a depth attachment for the opaque mechanical parts.
  const studio=new T.Scene();
  studio.add(new T.Mesh(new T.PlaneGeometry(2,2),new T.ShaderMaterial({
    depthWrite:false,depthTest:false,transparent:true,
    vertexShader:`
      varying vec2 vUv;
      void main(){vUv=uv;gl_Position=vec4(position.xy,0.,1.);}
    `,
    fragmentShader:`
      varying vec2 vUv;
      uniform sampler2D reflection;
      uniform vec2 span;
      uniform vec3 tint;
      uniform float pixel;
      void main(){
        vec2 p=(vUv-.5)*span;
        float y=p.y+1.29;
        vec2 grid=mat2(.84,.54,-.54,.84)*vec2(p.x,-y*3.6)/.52;
        vec2 dist=abs(fract(grid-.5)-.5)*.52/(pixel*vec2(2.7,3.57));
        float line=1.-smoothstep(.0,.95,min(dist.x,dist.y));
        float ground=exp(-y*y*3.7-p.x*p.x*.24);
        float spread=max(0.,-y);
        vec2 uv=vUv+vec2(0.,2.58/span.y);
        vec3 refl=texture2D(reflection,uv,.65+spread*4.).rgb;
        float pool=exp(-y*y*15.-p.x*p.x*.97);
        vec3 c=vec3(.063,.068,.078)+ground*(.147*line+.025)+tint*.084*pool;
        c+=refl*.5*exp(-spread*2.)*(1.-smoothstep(-.08,.22,y));
        gl_FragColor=vec4(c,smoothstep(0.,.09,vUv.y)*(1.-smoothstep(.06,.82,abs(y))));
      }`
  })));
  function instrument(m,tint){
    m.light=tint;
    const g=group(m.root,0,.14);
    g.scale.setScalar(.94);
    return g;
  }
  {
    // Cache fragments spiral into a bladed collector. The rim tracks selected bytes.
    const m=modes.cleanup,g=instrument(m,gold);
    g.rotation.set(.19,-.59,0);
    part(g,disc,alloy,navy,0,0,-.42,1.35,1.35,.48);
    const ribs=batch(g,tube,alloy,6);
    for(let i=0;i<6;i++)ribs.put(0,0,-.64+i*.085,1.37,1.37,1.37,i===2?gold:steel);
    part(g,disc,glass,ice,0,0,.31,1.23,1.23,.018);
    const rotor=group(g),blades=batch(rotor,panel,alloy,16);
    for(let i=0;i<16;i++){
      const a=i*tau/16;
      blades.put(.84*cos(a),.84*sin(a),0,.69,.25,.12,0xbf7330,a+.54,.48);
    }
    part(g,ring,alloy,navy,0,0,0,1.29);
    part(g,tube,neon,gold,0,0,.12,1.21);
    part(g,ring,alloy,steel,0,0,.11,.53);
    part(g,sphere,amberGlass,gold,0,0,.15,.49);
    rotor.name="Rotor";
    const meter=batch(g,panel,neon,48,false,"Selection");
    for(let i=0;i<48;i++){
      const a=tau*(.25-i/48);
      meter.put(1.44*cos(a),1.44*sin(a),0,.073,.132,.09,navy,a);
    }
    const dust=batch(g,cube,lit,64,true,"Dust");
    for(let i=0;i<64;i++)dust.put(0,0,0,1,1,1,i%3?gold:white);
  }
  {
    // Two independent, folded documents expose the same signature to a scan beam.
    const m=modes.duplicates,g=instrument(m,cyan);
    const shape=new T.Shape();
    shape.moveTo(-.61,-.93);shape.lineTo(.61,-.93);shape.lineTo(.61,.52);
    shape.lineTo(.2,.93);shape.lineTo(-.61,.93);shape.closePath();
    const sheet=solid(shape,.09,.035);
    for(const side of [-1,1]){
      const doc=group(g,side*.974);
      doc.rotation.set(.19,-side*.45,-side*.045);
      part(doc,sheet,alloy,0x256198,0,0,0,1);
      part(doc,sheet,glass,cyan,0,0,-.34,1.05);
      part(doc,sheet,glass,ice,0,0,.18,1.03);
      const pins=batch(doc,cube,lit,24);
      for(let i=0;i<24;i++)pins.put(-.55,-.8+.069*i,.105,i%4?.024:.056,.012,.013,cyan);
      const ink=batch(doc,cube,neon,7);
      ink.put(.39,.5,.1,.43,.035,.03,cyan);
      ink.put(.19,.71,.1,.035,.43,.03,cyan);
      for(let i=0;i<5;i++){
        const w=[.39,.86,.73,.84,.55][i];
        ink.put(-.44+w/2,.55-i*.154,.1,w,i?.03:.076,.02,i?ice:cyan);
      }
      const code=batch(doc,cube,neon,18,false,"Signature");
      for(let i=0;i<18;i++)code.put(-.43+i*.05,-.55,.11,.016,.36,.02,steel);
      const head=group(doc,0,0,.17);
      part(head,panel,neon,cyan,0,0,0,1.5,.036,.046);
      lamp(head,-side*.74,0,0,.064,cyan);
      head.name="Scanner";
    }
    const link=batch(g,panel,neon,2);
    for(const y of [-.08,.08])link.put(0,y,.36,.39,.056,.04,cyan);
  }
  {
    // Platter sectors represent the largest files, weighted by byte size.
    const m=modes.files,g=instrument(m,gold);
    g.rotation.x=.49;
    const stack=group(g);
    stack.rotation.x=-Math.PI/2;
    const disks=batch(stack,disc,alloy,4),rims=batch(stack,tube,neon,4);
    for(let i=0;i<4;i++){
      const z=i*.42-.65;
      disks.put(0,0,z,1.42,1.42,.29,navy);
      rims.put(0,0,z+.09,1.426,1.426,1.426,i===3?gold:ice);
    }
    const top=group(stack,0,0,.8);
    part(top,ring,alloy,silver,0,0,.04,.39);
    part(top,disc,neon,gold,0,0,.035,.23,.23,.09);
    const tracks=batch(top,hoop,lit,4);
    for(let i=0;i<4;i++)tracks.put(0,0,.1,.62+i*.2,.62+i*.2,1,navy);
    const arm=group(stack,1,-.68,1.03);
    arm.rotation.z=2.67;
    part(arm,panel,alloy,silver,.45,0,0,1,.17,.09);
    part(arm,disc,alloy,navy,0,0,0,.21,.21,.22);
    part(arm,ring,neon,cyan,0,0,.113,.136);
    lamp(arm,1,0,0,.067,gold);
    top.name="Platter";
    const cells=batch(top,sector(1.34,.83,tau/48-.03),alloy,48,false,"Files");
    for(let i=0;i<48;i++)cells.put(0,0,0,1,1,1,0x375070,i*tau/48);
    const leds=batch(stack,cube,neon,16);
    for(let i=0;i<16;i++){
      const a=4.15+i%4*.062;
      leds.put(1.43*cos(a),1.43*sin(a),Math.floor(i/4)*.42-.69,.047,.04,.054,i%4?cyan:white,a);
    }
  }
  {
    // A removable application module lifts out of its socket.
    const m=modes.apps,g=instrument(m,lilac);
    g.position.y=-.06;g.rotation.set(.42,-.62,0);
    part(g,panel,alloy,navy,0,-.71,0,2.21,.13,2.21);
    part(g,panel,glass,lilac,0,-.82,0,2.14,.08,2.14);
    const bus=batch(g,cube,neon,48);
    for(let i=0;i<24;i++){
      bus.put(-.93+i*.08,-.71,1.11,.028,.041,.025,i%5?lilac:cyan);
      bus.put(1.11,-.71,-.93+i*.08,.025,.041,.028,i%5?lilac:cyan);
    }
    const modules=batch(g,panel,alloy,18),lights=batch(g,cube,neon,18,false,"Apps");
    const plug=group(g,.62,.84,.62);
    part(plug,panel,alloy,lilac,0,0,0,.59);
    part(plug,panel,glass,lilac,0,0,0,.66);
    part(plug,panel,neon,white,0,0,.31,.34,.065,.042);
    const pins=batch(plug,cube,neon,9);
    for(let i=0;i<9;i++)pins.put((i%3-1)*.17,-.37,(Math.floor(i/3)-1)*.17,.045,.16,.045,cyan);
    plug.name="Plug";
    for(let i=0;i<17;i++){
      const x=(i%3-1)*.62,z=(Math.floor(i/3)%3-1)*.62,y=i<9?-.31:.31;
      modules.put(x,y,z,.575,.575,.575,i%3?0x394c82:0x5765a2);
      lights.put(x,y+.15,z+.296,.34,.043,.028,steel);
    }
  }
  {
    const m=modes.startup,g=instrument(m,mint);
    g.rotation.z=-.6;
    const hull=new T.LatheGeometry([[.01,1.49],[.18,1.3],[.32,1.06],[.425,.72],
      [.46,.4],[.45,-.22],[.35,-.66],[.04,-.66]].map(p=>new T.Vector2(...p)),48);
    part(g,hull,alloy,0xa3c7e9,0,0,0,1);
    const bands=group(g);
    bands.rotation.x=-Math.PI/2;
    part(bands,disc,alloy,navy,0,0,-.73,.32,.32,.23);
    part(bands,tube,neon,mint,0,0,-.84,.325);
    part(bands,ring,alloy,navy,0,0,-.46,.406);
    part(bands,tube,neon,mint,0,0,-.4,.425);
    part(g,ring,neon,mint,0,.35,.45,.219);
    part(g,disc,alloy,navy,0,.35,.44,.216,.216,.09);
    part(g,sphere,darkGlass,cyan,0,.35,.49,.19,.19,.1);
    const fin=new T.Shape();
    fin.moveTo(.31,.09);fin.lineTo(.83,-.49);fin.lineTo(.84,-.94);
    fin.lineTo(.33,-.63);fin.closePath();
    const fins=batch(g,solid(fin),alloy,2);
    for(const a of [0,Math.PI])fins.put(0,0,0,1,1,1,0x56e8bb,0,0,a);
    const vents=batch(g,cube,alloy,10);
    for(let i=0;i<10;i++)vents.put((i-4.5)*.062,-.163,.456-.009*(i-4.5)**2,.028,.145,.021,navy);
    part(bands,tube,alloy,navy,0,0,.72,.43);
    part(bands,tube,neon,mint,0,0,.755,.42);
    part(g,sphere,glass,cyan,0,.35,.51,.223,.223,.13);
    const jet=group(g,0,-.85);
    part(jet,new T.ConeGeometry(.24,.79,32).rotateZ(Math.PI),glass,mint,0,-.395,0,1);
    part(jet,sphere,amberGlass,mint,0,-.18,0,.14,.34,.14);
    g.name="Rocket";
    jet.name="Jet";
    const sparks=batch(jet,bead,gem,24,true,"Sparks");
    for(let i=0;i<24;i++)sparks.put(0,0,0,1,1,1,mint);
  }
  {
    const m=modes.privacy,g=instrument(m,cyan);
    const outline=new T.Shape();
    outline.moveTo(0,1.34);outline.quadraticCurveTo(.61,.99,1.19,.94);
    outline.bezierCurveTo(1.22,-.47,.93,-.94,0,-1.43);
    outline.bezierCurveTo(-.93,-.94,-1.22,-.47,-1.19,.94);
    outline.quadraticCurveTo(-.61,.99,0,1.34);
    const shield=solid(outline,.18,.06);
    part(g,shield,alloy,0x4883b2,0,0,0,1);
    part(g,shield,neon,cyan,0,0,.14,.92,.92,.32);
    part(g,shield,alloy,0x123760,0,0,.23,.884,.884,.54);
    part(g,shield,glass,ice,0,0,.34,.81,.81,.34);
    const cells=batch(g,new T.TorusGeometry(.107,.007,4,6),lit,105);
    for(let i=-4;i<=4;i++)for(let j=-5;j<=5;j++){
      const x=i*.167,y=(j+.5*(i%2))*.192;
      if(y<.91-.3*Math.abs(x)&&y>-.99+.88*x*x)
        cells.put(x,y,.315,1,1,1,0x26618d);
    }
    const lock=group(g,0,-.04,.5);
    const shackle=new T.TorusGeometry(.292,.066,12,40,Math.PI);
    part(lock,shackle,neon,cyan,0,.2,0,1);
    part(lock,panel,alloy,ice,0,-.15,0,.91,.69,.22);
    part(lock,disc,neon,cyan,0,-.08,.13,.106,.106,.04);
    part(lock,panel,neon,cyan,0,-.205,.13,.087,.19,.044);
    g.name="Shield";
    const traces=batch(g,bead,gem,12,true,"Traces");
    for(let i=0;i<12;i++)traces.put(0,0,0,.045,.045,.045,ice);
  }
  {
    // Chamfered heart, segmented score scale and a travelling ECG highlight.
    const m=modes.health,g=instrument(m,mint),heart=group(g);
    const shape=new T.Shape();
    shape.moveTo(0,.61);
    shape.bezierCurveTo(-.52,1.27,-1.32,.6,-.91,-.06);
    shape.quadraticCurveTo(-.68,-.49,0,-1.01);
    shape.quadraticCurveTo(.68,-.49,.91,-.06);
    shape.bezierCurveTo(1.32,.6,.52,1.27,0,.61);
    const body=solid(shape,.23,.135);
    part(heart,body,glass,mint,0,0,0,1.07);
    const filaments=batch(heart,cube,lit,200);
    for(let i=0;i<100;i++){
      const x=(i-49.5)*.019;
      const lo=-.98+.82*Math.abs(x)+.23*x*x,hi=.23+Math.sqrt(Math.max(0,.29-(Math.abs(x)-.48)**2));
      const h=(hi-lo)*(.27+.72*Math.abs(sin(i*15.22)));
      filaments.put(x,lo+h/2,.145,.009,h,.009,0x228f7a);
      filaments.put(x,lo+h,.15,.014,.042,.014,mint);
    }
    heart.name="Heart";
    batch(heart,body,glass,1,false,"HeartTint").put(0,0,0,.95,.95,.95,mint);
    const scale=batch(g,panel,neon,60,false,"Score");
    for(let i=0;i<60;i++){
      const a=tau*(.25-i/60);
      scale.put(1.39*cos(a),1.39*sin(a),0,.115,.074,.06,navy,a);
    }
    const path=[[-1.52,0],[-.84,0],[-.65,.16],[-.49,0],[-.28,0],[-.12,-.26],
      [.054,.52],[.23,-.36],[.4,0],[.57,0],[.72,.13],[.88,0],[1.52,0]];
    const wave=batch(g,cube,neon,path.length),dot=batch(g,bead,gem,1,true,"Pulse");
    dot.put(0,0,.5,.062,.062,.062,mint);
    m.pulsePath=path;
    for(let i=1;i<path.length;i++){
      const [x,y]=path[i-1],[u,v]=path[i];
      wave.put((x+u)/2,(y+v)/2,.47,Math.hypot(u-x,v-y)+.022,.038,.04,white,Math.atan2(v-y,u-x));
    }
  }
  return {modes,backdrop,studio};
}

module.exports = { models, T };
