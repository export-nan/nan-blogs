import sceneSource from './shader.glsl?raw';

export interface MousePosition {
  x: number;
  y: number;
  active: boolean;
}

export interface NoiseMode {
  active: boolean;
  density: number;
}

const VERTEX_SHADER = `#version 300 es
layout(location = 0) in vec2 aPosition;
out vec2 vTexCoord;

void main() {
    gl_Position = vec4(aPosition * 2.0 - 1.0, 0.0, 1.0);
    vTexCoord = aPosition;
}`;

// The disk animation uses multiples of 0.05 rad/s.
const ANIMATION_PERIOD_SECONDS = 40 * Math.PI;

function clampDensity(value: number | undefined) {
  return typeof value === 'number' && Number.isFinite(value) ? Math.min(1, Math.max(0, value)) : .35;
}

export default function main(gl: WebGL2RenderingContext, mousePosition: MousePosition, noiseMode?: NoiseMode): () => void {
  const shaders: WebGLShader[] = [];
  let program: WebGLProgram | null = null;
  let buffer: WebGLBuffer | null = null;
  let vertexArray: WebGLVertexArrayObject | null = null;
  let frame: number | null = null;
  let resizeObserver: ResizeObserver | undefined;
  let disposed = false;

  const dispose = () => {
    if (disposed) return;
    disposed = true;
    if (frame !== null) cancelAnimationFrame(frame);
    resizeObserver?.disconnect();
    gl.bindVertexArray(null);
    gl.bindBuffer(gl.ARRAY_BUFFER, null);
    gl.useProgram(null);
    if (vertexArray) gl.deleteVertexArray(vertexArray);
    if (buffer) gl.deleteBuffer(buffer);
    if (program) gl.deleteProgram(program);
    for (const shader of shaders) gl.deleteShader(shader);
  };

  const compile = (type: number, source: string) => {
    const shader = gl.createShader(type);
    if (!shader) throw new Error('Unable to allocate a WebGL shader.');
    shaders.push(shader);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      throw new Error(gl.getShaderInfoLog(shader) || 'Unable to compile a WebGL shader.');
    }
    return shader;
  };

  try {
    const vertex = compile(gl.VERTEX_SHADER, VERTEX_SHADER);
    const fragment = compile(gl.FRAGMENT_SHADER, sceneSource);
    program = gl.createProgram();
    if (!program) throw new Error('Unable to allocate a WebGL program.');
    gl.attachShader(program, vertex);
    gl.attachShader(program, fragment);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      throw new Error(gl.getProgramInfoLog(program) || 'Unable to link a WebGL program.');
    }
    for (const shader of shaders) {
      gl.detachShader(program, shader);
      gl.deleteShader(shader);
    }
    shaders.length = 0;

    const resolution = gl.getUniformLocation(program, 'iResolution');
    const pixelScale = gl.getUniformLocation(program, 'iPixelScale');
    const time = gl.getUniformLocation(program, 'iTime');
    const mouse = gl.getUniformLocation(program, 'iMouse');
    const pureNoise = gl.getUniformLocation(program, 'iPureNoise');
    const noiseDensity = gl.getUniformLocation(program, 'iNoiseDensity');
    const noiseViewport = gl.getUniformLocation(program, 'iNoiseViewport');

    buffer = gl.createBuffer();
    if (!buffer) throw new Error('Unable to allocate the WebGL vertex buffer.');
    vertexArray = gl.createVertexArray();
    if (!vertexArray) throw new Error('Unable to allocate the WebGL vertex array.');
    gl.bindVertexArray(vertexArray);
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([0, 0, 1, 0, 0, 1, 1, 1]), gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);
    gl.vertexAttribPointer(0, 2, gl.FLOAT, false, 0, 0);

    gl.disable(gl.BLEND);
    gl.disable(gl.DITHER);

    const canvas = gl.canvas;
    let displayedWidth = 0;
    let displayedHeight = 0;
    let emptySkyDrawn = false;
    if (typeof HTMLCanvasElement !== 'undefined' && canvas instanceof HTMLCanvasElement) {
      const bounds = canvas.getBoundingClientRect();
      displayedWidth = bounds.width;
      displayedHeight = bounds.height;
      if (typeof ResizeObserver !== 'undefined') {
        resizeObserver = new ResizeObserver(([entry]) => {
          displayedWidth = entry.contentRect.width;
          displayedHeight = entry.contentRect.height;
          emptySkyDrawn = false;
        });
        resizeObserver.observe(canvas);
      }
    }

    const startTime = performance.now();
    const render = (timestamp: number) => {
      if (disposed) return;
      const noiseActive = noiseMode?.active === true;
      const density = clampDensity(noiseMode?.density);
      const dpr = globalThis.devicePixelRatio || 1;
      const { width, height } = canvas;
      // Only a zero-density sky stays unchanged as the orbits advance.
      const emptySky = noiseActive && density === 0;
      if (emptySky && emptySkyDrawn) {
        frame = requestAnimationFrame(render);
        return;
      }
      emptySkyDrawn = emptySky;

      gl.useProgram(program);
      gl.bindVertexArray(vertexArray);
      gl.viewport(0, 0, width, height);
      gl.uniform2f(resolution, width, height);
      const scaleY = displayedHeight > 0 ? height / (displayedHeight * dpr) : 1;
      const scaleX = noiseActive && displayedWidth > 0 ? width / (displayedWidth * dpr) : 1;
      gl.uniform1f(pixelScale, Math.max(1, scaleX, scaleY));
      const active = mousePosition.active;
      gl.uniform2f(mouse, active ? mousePosition.x : 0, active ? mousePosition.y : 0);
      gl.uniform1f(time, ((timestamp - startTime) / 1000) % ANIMATION_PERIOD_SECONDS);
      gl.uniform1i(pureNoise, noiseActive ? 1 : 0);
      gl.uniform1f(noiseDensity, density);
      gl.uniform2f(noiseViewport, displayedWidth || width, displayedHeight || height);
      gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);

      frame = requestAnimationFrame(render);
    };
    render(startTime);
  } catch (error) {
    console.error('Unable to initialize the animated background:', error);
    dispose();
  }
  return dispose;
}
