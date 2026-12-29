package org.webrtc

import android.opengl.GLES20

/**
 * Tivoo's beauty and colour-filter shader, drawn with WebRTC's own drawer (works for camera textures, RGB and
 * YUV pictures). It lives in the org.webrtc package because that drawer is package-private.
 */
class TivooBeautyDrawer(fragmentShader: String) : RendererCommon.GlDrawer {
    @Volatile var strength = 0f
    /** 3x3 colour matrix (row by row) then 3 offsets, or null for no colour filter. */
    @Volatile var colorMatrix: FloatArray? = null
    /** The wider blur ring (off on older phones). */
    @Volatile var wide = true

    private var texelLoc = -1
    private var strengthLoc = -1
    private var wideLoc = -1
    private var useColorLoc = -1
    private var colorMatLoc = -1
    private var colorOffLoc = -1
    private val columns = FloatArray(9)

    private val inner = GlGenericDrawer(fragmentShader, object : GlGenericDrawer.ShaderCallbacks {
        override fun onNewShader(shader: GlShader) {
            texelLoc = shader.getUniformLocation("texel")
            strengthLoc = shader.getUniformLocation("strength")
            wideLoc = shader.getUniformLocation("wide")
            useColorLoc = shader.getUniformLocation("useColor")
            colorMatLoc = shader.getUniformLocation("colorMat")
            colorOffLoc = shader.getUniformLocation("colorOff")
        }

        override fun onPrepareShader(
            shader: GlShader, texMatrix: FloatArray, frameWidth: Int, frameHeight: Int,
            viewportWidth: Int, viewportHeight: Int,
        ) {
            GLES20.glUniform2f(texelLoc, 1f / frameWidth.coerceAtLeast(1), 1f / frameHeight.coerceAtLeast(1))
            GLES20.glUniform1f(strengthLoc, strength)
            GLES20.glUniform1f(wideLoc, if (wide) 1f else 0f)
            val m = colorMatrix
            if (m != null && m.size >= 12) {
                // GLSL wants the matrix column by column.
                for (row in 0 until 3) for (col in 0 until 3) columns[col * 3 + row] = m[row * 3 + col]
                GLES20.glUniformMatrix3fv(colorMatLoc, 1, false, columns, 0)
                GLES20.glUniform3f(colorOffLoc, m[9], m[10], m[11])
                GLES20.glUniform1f(useColorLoc, 1f)
            } else {
                GLES20.glUniform1f(useColorLoc, 0f)
            }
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
