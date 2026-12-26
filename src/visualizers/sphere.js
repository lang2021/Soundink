// SphereRenderer — Three.js 3D Icosahedron with GLSL shaders, particles, Bloom
// Three.js local npm package (no CDN)

import * as THREE from 'three';
import { EffectComposer } from 'three/addons/postprocessing/EffectComposer.js';
import { RenderPass } from 'three/addons/postprocessing/RenderPass.js';
import { UnrealBloomPass } from 'three/addons/postprocessing/UnrealBloomPass.js';

// ─── GLSL: Classic 3D Perlin Noise ────────────────────────────────────────────
const PERLIN_GLSL = /* glsl */`
vec3 mod289v3(vec3 x){ return x - floor(x*(1.0/289.0))*289.0; }
vec4 mod289v4(vec4 x){ return x - floor(x*(1.0/289.0))*289.0; }
vec4 permute(vec4 x){ return mod289v4(((x*34.0)+1.0)*x); }
vec4 taylorInvSqrt(vec4 r){ return 1.79284291400159 - 0.85373472095314*r; }
vec3 fade3(vec3 t){ return t*t*t*(t*(t*6.0-15.0)+10.0); }

float cnoise(vec3 P){
  vec3 Pi0=floor(P), Pi1=Pi0+vec3(1.0);
  Pi0=mod289v3(Pi0); Pi1=mod289v3(Pi1);
  vec3 Pf0=fract(P), Pf1=Pf0-vec3(1.0);
  vec4 ix=vec4(Pi0.x,Pi1.x,Pi0.x,Pi1.x);
  vec4 iy=vec4(Pi0.yy,Pi1.yy);
  vec4 iz0=Pi0.zzzz, iz1=Pi1.zzzz;
  vec4 ixy=permute(permute(ix)+iy);
  vec4 ixy0=permute(ixy+iz0), ixy1=permute(ixy+iz1);
  vec4 gx0=ixy0*(1.0/7.0), gy0=fract(floor(gx0)*(1.0/7.0))-0.5;
  gx0=fract(gx0);
  vec4 gz0=vec4(0.5)-abs(gx0)-abs(gy0);
  vec4 sz0=step(gz0,vec4(0.0));
  gx0-=sz0*(step(0.0,gx0)-0.5); gy0-=sz0*(step(0.0,gy0)-0.5);
  vec4 gx1=ixy1*(1.0/7.0), gy1=fract(floor(gx1)*(1.0/7.0))-0.5;
  gx1=fract(gx1);
  vec4 gz1=vec4(0.5)-abs(gx1)-abs(gy1);
  vec4 sz1=step(gz1,vec4(0.0));
  gx1-=sz1*(step(0.0,gx1)-0.5); gy1-=sz1*(step(0.0,gy1)-0.5);
  vec3 g000=vec3(gx0.x,gy0.x,gz0.x), g100=vec3(gx0.y,gy0.y,gz0.y);
  vec3 g010=vec3(gx0.z,gy0.z,gz0.z), g110=vec3(gx0.w,gy0.w,gz0.w);
  vec3 g001=vec3(gx1.x,gy1.x,gz1.x), g101=vec3(gx1.y,gy1.y,gz1.y);
  vec3 g011=vec3(gx1.z,gy1.z,gz1.z), g111=vec3(gx1.w,gy1.w,gz1.w);
  vec4 norm0=taylorInvSqrt(vec4(dot(g000,g000),dot(g010,g010),dot(g100,g100),dot(g110,g110)));
  g000*=norm0.x; g010*=norm0.y; g100*=norm0.z; g110*=norm0.w;
  vec4 norm1=taylorInvSqrt(vec4(dot(g001,g001),dot(g011,g011),dot(g101,g101),dot(g111,g111)));
  g001*=norm1.x; g011*=norm1.y; g101*=norm1.z; g111*=norm1.w;
  float n000=dot(g000,Pf0), n100=dot(g100,vec3(Pf1.x,Pf0.yz));
  float n010=dot(g010,vec3(Pf0.x,Pf1.y,Pf0.z)), n110=dot(g110,vec3(Pf1.xy,Pf0.z));
  float n001=dot(g001,vec3(Pf0.xy,Pf1.z)), n101=dot(g101,vec3(Pf1.x,Pf0.y,Pf1.z));
  float n011=dot(g011,vec3(Pf0.x,Pf1.yz)), n111=dot(g111,Pf1);
  vec3 fade_xyz=fade3(Pf0);
  vec4 n_z=mix(vec4(n000,n100,n010,n110),vec4(n001,n101,n011,n111),fade_xyz.z);
  vec2 n_yz=mix(n_z.xy,n_z.zw,fade_xyz.y);
  return 2.2*mix(n_yz.x,n_yz.y,fade_xyz.x);
}
`;

// ─── Icosahedron vertex shader ─────────────────────────────────────────────────
const ICO_VERT = /* glsl */`
${PERLIN_GLSL}

uniform float uTime;
uniform float uAmplitude;
uniform float uBass;
uniform float uMid;
uniform float uTreble;

varying float vDisplace;
varying vec3  vNormal;

void main(){
  vNormal = normal;

  // Layered noise: coarse shape + fine detail
  float n1 = cnoise(position * 1.2 + uTime * 0.25);
  float n2 = cnoise(position * 2.8 + uTime * 0.5) * 0.4;
  float n3 = cnoise(position * 5.5 + uTime * 0.8) * 0.15;
  float noise = n1 + n2 + n3;

  // Audio reactivity: bass deforms strongly, treble adds fine ripple
  float audioForce = uAmplitude * 0.7 + uBass * 0.5 + uMid * 0.2 + uTreble * 0.1;
  float disp = noise * 0.28 * (1.0 + audioForce * 2.5);

  vDisplace = disp;

  vec3 newPos = position + normal * disp;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(newPos, 1.0);
}
`;

// ─── Icosahedron fragment shader ──────────────────────────────────────────────
const ICO_FRAG = /* glsl */`
uniform vec3  uColor1;
uniform vec3  uColor2;
uniform float uAmplitude;

varying float vDisplace;
varying vec3  vNormal;

void main(){
  float t = clamp(vDisplace * 2.0 + 0.5, 0.0, 1.0);
  vec3 col = mix(uColor1, uColor2, t);

  // Fresnel-like rim glow
  float rim = 1.0 - abs(dot(normalize(vNormal), vec3(0.0, 0.0, 1.0)));
  col += uColor2 * rim * rim * (0.4 + uAmplitude * 0.6);

  float alpha = 0.75 + uAmplitude * 0.2;
  gl_FragColor = vec4(col, alpha);
}
`;

// ─── Inner glow sphere shaders ────────────────────────────────────────────────
const GLOW_VERT = /* glsl */`
varying vec3 vNormal;
void main(){
  vNormal = normalize(normalMatrix * normal);
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}
`;

const GLOW_FRAG = /* glsl */`
uniform vec3  uColor;
uniform float uAmplitude;
varying vec3  vNormal;

void main(){
  float rim = pow(1.0 - abs(dot(vNormal, vec3(0.0,0.0,1.0))), 2.5);
  float core = 0.12 + uAmplitude * 0.15;
  float alpha = clamp(rim * (0.6 + uAmplitude * 0.4) + core, 0.0, 0.9);
  gl_FragColor = vec4(uColor, alpha);
}
`;

// ─── Particle vertex shader ────────────────────────────────────────────────────
const PARTICLE_VERT = /* glsl */`
uniform float uTime;
uniform float uAmplitude;

attribute float aOffset;
attribute float aSpeed;
attribute float aRadius;

varying float vAlpha;

void main(){
  // Orbit particles outward with audio
  float t = uTime * aSpeed + aOffset;
  float r = aRadius * (1.0 + uAmplitude * 0.6);
  vec3 pos = position;
  pos.x += sin(t) * r * 0.15;
  pos.y += cos(t * 1.3) * r * 0.15;
  pos.z += sin(t * 0.7 + 1.0) * r * 0.1;

  vAlpha = 0.3 + uAmplitude * 0.5;

  vec4 mv = modelViewMatrix * vec4(pos, 1.0);
  gl_PointSize = (2.5 + uAmplitude * 3.0) * (200.0 / -mv.z);
  gl_Position = projectionMatrix * mv;
}
`;

const PARTICLE_FRAG = /* glsl */`
uniform vec3 uColor;
varying float vAlpha;

void main(){
  // Soft circular point
  float d = length(gl_PointCoord - vec2(0.5));
  if(d > 0.5) discard;
  float alpha = (1.0 - d * 2.0) * vAlpha;
  gl_FragColor = vec4(uColor, alpha);
}
`;

// ─── SphereRenderer class ──────────────────────────────────────────────────────
export class SphereRenderer {
  constructor(container, audioEngine, store) {
    this.container = container;
    this.audio = audioEngine;
    this.store = store;

    this.renderer = null;
    this.scene = null;
    this.camera = null;
    this.composer = null;

    this.icoMesh = null;
    this.glowMesh = null;
    this.particles = null;

    this.icoMat = null;
    this.glowMat = null;
    this.particleMat = null;

    this.clock = new THREE.Clock();
    this._rafId = null;
    this._active = false;
  }

  init() {
    const { container, store } = this;
    const W = container.clientWidth;
    const H = container.clientHeight;
    const theme = store.getTheme();

    // ── Scene & Camera ──
    this.scene = new THREE.Scene();
    this.scene.background = new THREE.Color(theme.bgHex);

    this.camera = new THREE.PerspectiveCamera(60, W / H, 0.1, 100);
    this.camera.position.set(0, 0, 3.2);

    // ── Renderer ──
    this.renderer = new THREE.WebGLRenderer({ antialias: true });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2));
    this.renderer.setSize(W, H);
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 1.2;
    container.appendChild(this.renderer.domElement);

    // ── Icosahedron ──
    const icoGeo = new THREE.IcosahedronGeometry(1, 6);
    this.icoMat = new THREE.ShaderMaterial({
      vertexShader: ICO_VERT,
      fragmentShader: ICO_FRAG,
      wireframe: true,
      transparent: true,
      uniforms: {
        uTime:      { value: 0 },
        uAmplitude: { value: 0 },
        uBass:      { value: 0 },
        uMid:       { value: 0 },
        uTreble:    { value: 0 },
        uColor1:    { value: new THREE.Color(theme.primary) },
        uColor2:    { value: new THREE.Color(theme.accent) },
      },
    });
    this.icoMesh = new THREE.Mesh(icoGeo, this.icoMat);
    this.scene.add(this.icoMesh);

    // ── Inner glow sphere ──
    const glowGeo = new THREE.SphereGeometry(1.08, 32, 32);
    this.glowMat = new THREE.ShaderMaterial({
      vertexShader: GLOW_VERT,
      fragmentShader: GLOW_FRAG,
      transparent: true,
      side: THREE.BackSide,
      depthWrite: false,
      uniforms: {
        uColor:     { value: new THREE.Color(theme.primary) },
        uAmplitude: { value: 0 },
      },
    });
    this.glowMesh = new THREE.Mesh(glowGeo, this.glowMat);
    this.scene.add(this.glowMesh);

    // ── Particles ──
    this._buildParticles(theme);

    // ── Post-processing: Bloom ──
    this.composer = new EffectComposer(this.renderer);
    this.composer.addPass(new RenderPass(this.scene, this.camera));

    const bloom = new UnrealBloomPass(
      new THREE.Vector2(W, H),
      1.6,   // strength
      0.4,   // radius
      0.2    // threshold
    );
    this.composer.addPass(bloom);

    // ── Ambient light ──
    this.scene.add(new THREE.AmbientLight(0xffffff, 0.2));

    this._active = true;
    this._animate();
  }

  _buildParticles(theme) {
    const COUNT = 900;
    const positions = new Float32Array(COUNT * 3);
    const offsets   = new Float32Array(COUNT);
    const speeds    = new Float32Array(COUNT);
    const radii     = new Float32Array(COUNT);

    for (let i = 0; i < COUNT; i++) {
      // Distribute on sphere shell with some spread
      const phi   = Math.acos(2 * Math.random() - 1);
      const theta = Math.random() * Math.PI * 2;
      const r     = 1.4 + Math.random() * 0.8;
      positions[i * 3]     = r * Math.sin(phi) * Math.cos(theta);
      positions[i * 3 + 1] = r * Math.sin(phi) * Math.sin(theta);
      positions[i * 3 + 2] = r * Math.cos(phi);
      offsets[i] = Math.random() * Math.PI * 2;
      speeds[i]  = 0.3 + Math.random() * 0.7;
      radii[i]   = 0.8 + Math.random() * 0.5;
    }

    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.BufferAttribute(positions, 3));
    geo.setAttribute('aOffset',  new THREE.BufferAttribute(offsets, 1));
    geo.setAttribute('aSpeed',   new THREE.BufferAttribute(speeds, 1));
    geo.setAttribute('aRadius',  new THREE.BufferAttribute(radii, 1));

    this.particleMat = new THREE.ShaderMaterial({
      vertexShader: PARTICLE_VERT,
      fragmentShader: PARTICLE_FRAG,
      transparent: true,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
      uniforms: {
        uTime:      { value: 0 },
        uAmplitude: { value: 0 },
        uColor:     { value: new THREE.Color(theme.particle) },
      },
    });

    this.particles = new THREE.Points(geo, this.particleMat);
    this.scene.add(this.particles);
  }

  _animate() {
    if (!this._active) return;
    this._rafId = requestAnimationFrame(() => this._animate());

    const t = this.clock.getElapsedTime();
    const amp  = this.audio.getAverageAmplitude();
    const bass = this.audio.getBass();
    const mid  = this.audio.getMid();
    const tre  = this.audio.getTreble();

    // Update shader uniforms
    const u = this.icoMat.uniforms;
    u.uTime.value      = t;
    u.uAmplitude.value = amp;
    u.uBass.value      = bass;
    u.uMid.value       = mid;
    u.uTreble.value    = tre;

    this.glowMat.uniforms.uAmplitude.value = amp;

    this.particleMat.uniforms.uTime.value      = t;
    this.particleMat.uniforms.uAmplitude.value = amp;

    // Rotate icosahedron slowly + audio boost
    this.icoMesh.rotation.x = t * 0.08 + bass * 0.3;
    this.icoMesh.rotation.y = t * 0.12 + mid  * 0.2;
    this.icoMesh.rotation.z = t * 0.05;

    this.particles.rotation.y = -t * 0.05;
    this.particles.rotation.x = t * 0.02;

    // Pulse glow mesh scale with bass
    const s = 1.0 + bass * 0.15;
    this.glowMesh.scale.setScalar(s);

    this.composer.render();
  }

  updateTheme(theme) {
    if (!this.icoMat) return;
    this.icoMat.uniforms.uColor1.value.set(theme.primary);
    this.icoMat.uniforms.uColor2.value.set(theme.accent);
    this.glowMat.uniforms.uColor.value.set(theme.primary);
    this.particleMat.uniforms.uColor.value.set(theme.particle);
    if (this.scene) this.scene.background = new THREE.Color(theme.bgHex);
  }

  resize(W, H) {
    if (!this.renderer) return;
    this.camera.aspect = W / H;
    this.camera.updateProjectionMatrix();
    this.renderer.setSize(W, H);
    this.composer.setSize(W, H);
  }

  destroy() {
    this._active = false;
    if (this._rafId) cancelAnimationFrame(this._rafId);

    // Dispose Three.js objects
    [this.icoMesh, this.glowMesh, this.particles].forEach((obj) => {
      if (!obj) return;
      obj.geometry?.dispose();
      obj.material?.dispose();
    });

    this.composer?.dispose();
    this.renderer?.dispose();

    // Remove canvas from DOM
    if (this.renderer?.domElement?.parentNode) {
      this.renderer.domElement.parentNode.removeChild(this.renderer.domElement);
    }

    this.renderer = null;
    this.scene = null;
    this.camera = null;
    this.composer = null;
    this.icoMesh = null;
    this.glowMesh = null;
    this.particles = null;
  }
}
