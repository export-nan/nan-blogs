<script setup lang="ts">
import { Blog } from "vuepress-theme-hope/blog";
import { computed, onMounted, onUnmounted, reactive, ref } from "vue";
import webgl, { type MousePosition, type NoiseMode } from './shader.ts';

const webglCanvas = ref<HTMLCanvasElement|null>(null);
const heroInfoVisible = ref(true);
const canUseNoiseMode = ref(false);
const noiseMode = reactive<NoiseMode>({ active: false, density: .35 });
const densityPercent = computed({
  get: () => Math.round(noiseMode.density * 100),
  set: (value: number) => { noiseMode.density = value / 100; },
});
const width = 1920;
const height = 1080;
let cleanup: (() => void) | undefined;

const toggleHeroInfo = (event: MouseEvent) => {
  if (noiseMode.active) return;
  if (!(event.target instanceof Element)) return;
  if (!event.target.closest(".vp-blog-hero, .vp-blog-hero-info, .webgl-canvas")) return;

  heroInfoVisible.value = !heroInfoVisible.value;
};

const toggleNoiseMode = () => {
  if (canUseNoiseMode.value) noiseMode.active = !noiseMode.active;
};

onMounted(() => {
  const canvas = webglCanvas.value;
  if (!canvas) return;
  const gl = canvas.getContext('webgl2');
  if (!gl) {
    console.warn('WebGL 2 is unavailable; the animated background is disabled.');
    return;
  }
  gl.clearColor(0.0, 0.0, 0.0, 1.0);
  const desktop = window.matchMedia('(min-width: 768px) and (hover: hover) and (pointer: fine)');
  const syncDesktop = () => {
    canUseNoiseMode.value = desktop.matches;
    if (!desktop.matches) noiseMode.active = false;
  };
  syncDesktop();
  desktop.addEventListener('change', syncDesktop);
  const mousePosition: MousePosition = { x: 0, y: 0, active: false };
  const updatePointer = (event: PointerEvent) => {
    const rect = canvas.getBoundingClientRect();
    if (rect.width === 0 || rect.height === 0) {
      mousePosition.active = false;
      return;
    }
    mousePosition.x = (event.clientX - rect.left) / rect.width * 2 - 1;
    mousePosition.y = 1 - (event.clientY - rect.top) / rect.height * 2;
    mousePosition.active = Math.abs(mousePosition.x) <= 1 && Math.abs(mousePosition.y) <= 1;
  };
  const resetPointer = () => { mousePosition.active = false; };
  const releasePointer = (event: PointerEvent) => {
    if (event.pointerType !== 'mouse') resetPointer();
  };
  const leaveWindow = (event: PointerEvent) => {
    if (!event.relatedTarget) resetPointer();
  };
  const dispose = webgl(gl, mousePosition, noiseMode);
  window.addEventListener('pointermove', updatePointer);
  window.addEventListener('pointerdown', updatePointer);
  window.addEventListener('pointerup', releasePointer);
  window.addEventListener('pointercancel', resetPointer);
  window.addEventListener('pointerout', leaveWindow);
  window.addEventListener('blur', resetPointer);
  cleanup = () => {
    desktop.removeEventListener('change', syncDesktop);
    window.removeEventListener('pointermove', updatePointer);
    window.removeEventListener('pointerdown', updatePointer);
    window.removeEventListener('pointerup', releasePointer);
    window.removeEventListener('pointercancel', resetPointer);
    window.removeEventListener('pointerout', leaveWindow);
    window.removeEventListener('blur', resetPointer);
    // An instance mounted before a renderer hot update may hold the old void return.
    if (typeof dispose === 'function') dispose();
  };
});

onUnmounted(() => { cleanup?.(); });

</script>

<template>
  <div
    class="shader-blog-home"
    :class="{ 'hero-info-hidden': !heroInfoVisible || noiseMode.active }"
    @click="toggleHeroInfo"
  >
    <Blog>
      <template #heroBg>
        <canvas ref="webglCanvas" class="webgl-canvas" :class="{ 'is-pure-noise': noiseMode.active }"
          :width="width" :height="height" aria-hidden="true"></canvas>
        <template v-if="canUseNoiseMode">
          <button type="button" class="noise-toggle" :aria-pressed="noiseMode.active"
            :aria-controls="noiseMode.active ? 'home-noise-controls' : undefined" @click.stop="toggleNoiseMode">
            <span class="noise-toggle-dot" aria-hidden="true"></span>
            纯噪声模式
          </button>
          <div v-if="noiseMode.active" id="home-noise-controls" class="noise-controls" @click.stop>
            <label class="noise-control noise-control-density">
              <span>噪声密度</span>
              <output aria-hidden="true">{{ densityPercent }}%</output>
              <input v-model.number="densityPercent" type="range" min="0" max="100" step="1"
                aria-label="噪声密度" aria-orientation="vertical" :aria-valuetext="`${densityPercent}%`">
            </label>
          </div>
        </template>
      </template>
    </Blog>
  </div>
</template>
<style scoped>
.webgl-canvas {
  position: absolute;
  width: auto;
  height: 100%;
  background-color: #0000;
}

.webgl-canvas.is-pure-noise { width: 100%; }

.noise-toggle,
.noise-control {
  border: 1px solid rgb(167 197 231 / 25%);
  color: #e5eefb;
  background: rgb(10 20 35 / 90%);
  font: inherit;
}

.shader-blog-home .noise-toggle {
  position: absolute;
  z-index: 3;
  right: clamp(1rem, 3vw, 3rem);
  bottom: 1.5rem;
  display: inline-flex;
  align-items: center;
  gap: .5rem;
  border-radius: 999px;
  padding: .55rem .9rem;
  font-size: .875rem;
  cursor: pointer;
}

.noise-toggle:hover,
.noise-toggle[aria-pressed='true'] {
  border-color: #8dbffa;
  background: #162c48;
}

.noise-toggle-dot {
  width: .5rem;
  height: .5rem;
  border: 1px solid #8dbffa;
  border-radius: 50%;
}

.noise-toggle[aria-pressed='true'] .noise-toggle-dot { background: #a3ceff; }

.shader-blog-home .noise-controls {
  position: absolute;
  z-index: 3;
  inset: 0;
  pointer-events: none;
}

.noise-control {
  position: absolute;
  top: 50%;
  display: grid;
  justify-items: center;
  gap: .5rem;
  min-width: 4.5rem;
  padding: .8rem .55rem .95rem;
  transform: translateY(-50%);
  border-radius: .75rem;
  font-size: .8rem;
  pointer-events: auto;
}

.noise-control-density { left: clamp(1rem, 3vw, 3rem); }
.noise-control output {
  color: #b9d9ff;
  font: 600 1rem/1.3 ui-monospace, monospace;
  font-variant-numeric: tabular-nums;
}

.noise-control input {
  writing-mode: vertical-lr;
  direction: rtl;
  width: 1.25rem;
  height: clamp(5rem, 19vh, 10rem);
  margin: 0;
  accent-color: #a3ceff;
  color-scheme: dark;
  cursor: pointer;
}

.noise-toggle:focus-visible,
.noise-control input:focus-visible { outline: 2px solid #b9d9ff; outline-offset: 3px; }

:global(.shader-blog-home .vp-blog-hero-info) {
  user-select: none;
  -webkit-user-select: none;
  transition:
    opacity .32s ease,
    transform .32s ease,
    visibility .32s ease;
}

:global(.shader-blog-home.hero-info-hidden .vp-blog-hero-info) {
  opacity: 0;
  visibility: hidden;
  pointer-events: none;
  transform: translateY(-18px) scale(.98);
}
</style>
