package org.webrtc

import android.opengl.GLES20

/**
 * Tivoo's beauty shader, drawn with WebRTC's own drawer (works for camera textures, RGB and
 * YUV pictures). It lives in the org.webrtc package because that drawer is package-private.
 */
class TivooBeautyDrawer(fragmentShader: String) : RendererCommon.GlDrawer {
    @Volatile var strength = 0f

    private var texelLoc = -1
    private var strengthLoc = -1

    private val inner = GlGenericDrawer(fragmentShader, object : GlGenericDrawer.ShaderCallbacks {
        override fun onNewShader(shader: GlShader) {
            texelLoc = shader.getUniformLocation("texel")
            strengthLoc = shader.getUniformLocation("strength")
        }

        override fun onPrepareShader(
            shader: GlShader, texMatrix: FloatArray, frameWidth: Int, frameHeight: Int,
            viewportWidth: Int, viewportHeight: Int,
        ) {
            GLES20.glUniform2f(texelLoc, 1f / frameWidth.coerceAtLeast(1), 1f / frameHeight.coerceAtLeast(1))
            GLES20.glUniform1f(strengthLoc, strength)
        }
    })

    override fun drawOes(
        oesTextureId: Int, texMatrix: FloatArray, frameWidth: Int, frameHeight: Int,
        viewportX: Int, viewportY: Int, viewportWidth: Int, viewportHeight: Int,
    ) = inner.drawOes(oesTextureId, texMatrix, frameWidth, frameHeight, viewportX, viewportY, viewportWidth, viewportHeight)

    override fun drawRgb(
        textureId: Int, texMatrix: FloatArray, frameWidth: Int, frameHeight: Int,
        viewportX: Int, viewportY: Int, viewportWidth: Int, viewportHeight: Int,
    ) = inner.drawRgb(textureId, texMatrix, frameWidth, frameHeight, viewportX, viewportY, viewportWidth, viewportHeight)

    override fun drawYuv(
        yuvTextures: IntArray, texMatrix: FloatArray, frameWidth: Int, frameHeight: Int,
        viewportX: Int, viewportY: Int, viewportWidth: Int, viewportHeight: Int,
    ) = inner.drawYuv(yuvTextures, texMatrix, frameWidth, frameHeight, viewportX, viewportY, viewportWidth, viewportHeight)

    override fun release() = inner.release()
}
