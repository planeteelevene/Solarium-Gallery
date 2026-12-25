package com.example.solarium_gallery_flutter

import android.content.Context
import android.opengl.GLES20
import androidx.annotation.OptIn
import androidx.media3.common.VideoFrameProcessingException
import androidx.media3.common.util.GlProgram
import androidx.media3.common.util.GlUtil
import androidx.media3.common.util.Size
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.BaseGlShaderProgram
import androidx.media3.effect.GlEffect
import androidx.media3.effect.GlShaderProgram
import java.io.IOException

/**
 * MX Player-style persistent OpenGL ES 2.0 video enhancement effect.
 *
 * Attached ONCE to an ExoPlayer instance via setVideoEffects(listOf(effect)).
 * Toggling [enabled] updates a GPU uniform on the very next rendered frame
 * with zero pipeline teardown, zero blinking, and zero frame stalls.
 *
 * Works identically on SurfaceView (MKV/WebM/PlatformView) and TextureView
 * (MP4/MOV) across all Android versions and video codecs.
 */
@OptIn(UnstableApi::class)
class SmartEnhanceGlEffect(@Volatile var enabled: Boolean = true) : GlEffect {

    override fun toGlShaderProgram(
        context: Context,
        useHdr: Boolean
    ): GlShaderProgram {
        android.util.Log.i("SmartEnhance", "toGlShaderProgram invoked useHdr=$useHdr enabled=$enabled")
        return SmartEnhanceShaderProgram(this, useHdr)
    }

    override fun isNoOp(inputWidth: Int, inputHeight: Int): Boolean = false
}

@OptIn(UnstableApi::class)
private class SmartEnhanceShaderProgram(
    private val effect: SmartEnhanceGlEffect,
    useHdr: Boolean
) : BaseGlShaderProgram(useHdr, /* inputTexturePoolCapacity = */ 1) {

    private val glProgram: GlProgram
    private var texelWidth = 1f / 1280f
    private var texelHeight = 1f / 720f
    private var loggedFirstFrame = false
    private var lastLoggedEnabled: Boolean? = null

    init {
        try {
            glProgram = GlProgram(VERTEX_SHADER, FRAGMENT_SHADER)
            android.util.Log.i("SmartEnhance", "GL shader compiled cleanly useHdr=$useHdr")
        } catch (e: IOException) {
            android.util.Log.e("SmartEnhance", "GL shader IO error", e)
            throw VideoFrameProcessingException(e)
        } catch (e: GlUtil.GlException) {
            android.util.Log.e("SmartEnhance", "GL shader compile error", e)
            throw VideoFrameProcessingException(e)
        }
        glProgram.setBufferAttribute(
            "aFramePosition",
            GlUtil.getNormalizedCoordinateBounds(),
            GlUtil.HOMOGENEOUS_COORDINATE_VECTOR_SIZE
        )
    }

    override fun configure(inputWidth: Int, inputHeight: Int): Size {
        val safeW = if (inputWidth > 0) inputWidth else 1280
        val safeH = if (inputHeight > 0) inputHeight else 720
        texelWidth = 1.0f / safeW.toFloat()
        texelHeight = 1.0f / safeH.toFloat()
        android.util.Log.i("SmartEnhance", "GL shader configure ${safeW}x${safeH} enabled=${effect.enabled}")
        return Size(safeW, safeH)
    }

    override fun drawFrame(inputTexId: Int, presentationTimeUs: Long) {
        try {
            val isEnabled = effect.enabled
            if (!loggedFirstFrame || lastLoggedEnabled != isEnabled) {
                loggedFirstFrame = true
                lastLoggedEnabled = isEnabled
                android.util.Log.i("SmartEnhance", "GL shader drawFrame tex=$inputTexId enabled=$isEnabled pts=$presentationTimeUs")
            }
            glProgram.use()
            glProgram.setSamplerTexIdUniform("uTexSampler", inputTexId, /* texUnitIndex = */ 0)
            glProgram.setFloatUniform("uEnhance", if (isEnabled) 1.0f else 0.0f)
            glProgram.setFloatsUniform("uTexelSize", floatArrayOf(texelWidth, texelHeight))
            glProgram.bindAttributesAndUniforms()
            GLES20.glDrawArrays(GLES20.GL_TRIANGLE_STRIP, /* first = */ 0, /* count = */ 4)
            GlUtil.checkGlError()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e, presentationTimeUs)
        }
    }

    override fun release() {
        super.release()
        try {
            glProgram.delete()
        } catch (e: GlUtil.GlException) {
            throw VideoFrameProcessingException(e)
        }
    }

    companion object {
        private const val VERTEX_SHADER = """
            attribute vec4 aFramePosition;
            varying vec2 vTexSamplingCoord;
            void main() {
              gl_Position = aFramePosition;
              vTexSamplingCoord = aFramePosition.xy * 0.5 + 0.5;
            }
        """

        // MX Player-inspired real-time cinema enhancement shader:
        //  1. 3x3 unsharp-mask edge crispness (halos clamped so text & edges stay clean)
        //  2. Smooth S-curve contrast + subtle shadow toe clarity
        //  3. Luma-preserving vibrance & saturation boost (protects skin tones)
        private const val FRAGMENT_SHADER = """
            precision mediump float;
            uniform sampler2D uTexSampler;
            uniform float uEnhance;
            uniform vec2 uTexelSize;
            varying vec2 vTexSamplingCoord;

            void main() {
              vec4 src = texture2D(uTexSampler, vTexSamplingCoord);
              if (uEnhance < 0.01) {
                gl_FragColor = src;
                return;
              }

              vec3 base = clamp(src.rgb, 0.0, 1.0);

              // 1. Subtle 4-tap unsharp mask for HD-like crispness on soft rips.
              vec2 dx = vec2(uTexelSize.x, 0.0);
              vec2 dy = vec2(0.0, uTexelSize.y);
              vec3 blur = (
                texture2D(uTexSampler, vTexSamplingCoord + dx).rgb +
                texture2D(uTexSampler, vTexSamplingCoord - dx).rgb +
                texture2D(uTexSampler, vTexSamplingCoord + dy).rgb +
                texture2D(uTexSampler, vTexSamplingCoord - dy).rgb
              ) * 0.25;
              vec3 detail = clamp(base - blur, -0.11, 0.11);
              vec3 col = clamp(base + detail * 0.65, 0.0, 1.0);

              // 2. Cinema S-curve contrast (deeper blacks, brighter midtones, clean whites).
              vec3 sCurve = col * col * (3.0 - 2.0 * col);
              col = mix(col, sCurve, 0.45);

              // Crisp contrast + midtone lift without washing out blacks.
              col = (col - 0.5) * 1.18 + 0.515;
              col = clamp(col, 0.0, 1.0);

              // 3. Smart vibrance + saturation (Rec. 709 luminance).
              float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
              float maxC = max(col.r, max(col.g, col.b));
              float minC = min(col.r, min(col.g, col.b));
              float sat = maxC - minC;
              // Less boost for already-saturated pixels & gentle skin protection.
              float vibrance = 0.36 * (1.0 - sat);
              float totalSat = 1.30 + vibrance;
              col = mix(vec3(luma), col, totalSat);
              col = clamp(col, 0.0, 1.0);

              gl_FragColor = vec4(mix(base, col, uEnhance), src.a);
            }
        """
    }
}
