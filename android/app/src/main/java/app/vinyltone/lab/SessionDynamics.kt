package app.vinyltone.lab

import android.media.audiofx.AudioEffect
import android.media.audiofx.DynamicsProcessing as DP
import kotlin.math.abs

/** Session insert only. No global mix, microphone, or second playback stream. */
object SessionDynamics {
    // Android expects upper cutoffs. Measure the DSP at the corresponding band centres.
    val centers = intArrayOf(31,63,125,250,500,1000,2000,4000,8000,16000)
    private val edges = intArrayOf(45,90,180,355,710,1420,2840,5680,11360,20000)
    fun open(id:Int):DP {
        require(id > 0)
        val config = DP.Config.Builder(DP.VARIANT_FAVOR_FREQUENCY_RESOLUTION,2,
            true,centers.size,false,0,false,0,false)
            .setPreferredFrameDuration(20f).build()
        val fx = DP(0,id,config)
        try {
            check(fx.hasControl() && !fx.enabled)
            val actual = fx.config
            check(!actual.isMbcInUse && !actual.isLimiterInUse)
            return fx
        } catch (e:Exception) {
            fx.release()
            throw e
        }
    }

    fun applyProfile(fx:DP, gains:IntArray):FloatArray {
        check(fx.hasControl())
        require(gains.size == centers.size)
        val eq = DP.Eq(true,true,centers.size)
        for (i in centers.indices) {
            eq.setBand(i,DP.EqBand(true,edges[i].toFloat(),gains[i].coerceIn(-1200,0)/100f))
        }
        fx.setPreEqAllChannelsTo(eq)
        val actual = FloatArray(centers.size)
        val channels = fx.channelCount
        check(channels > 0)
        for (ch in 0 until channels) {
            val readEq = fx.getPreEqByChannelIndex(ch)
            check(readEq.isEnabled)
            for (i in centers.indices) {
                actual[i] = readEq.getBand(i).gain
                check(abs(actual[i]-eq.getBand(i).gain)<.1f)
            }
        }
        check(fx.setEnabled(true)==AudioEffect.SUCCESS && fx.enabled)
        return actual
    }
}
