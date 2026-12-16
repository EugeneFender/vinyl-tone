package app.vinyltone.lab

data class Band(val hz:Int, val gain:Float=0f, val q:Float=.71f, val kind:Int=0, val enabled:Boolean=true)

object Equalization {
    private fun low(f:Int,g:Float=0f)=Band(f,g,kind=1)
    private fun high(f:Int,g:Float=0f)=Band(f,g,kind=2)
    val presets=listOf(
        listOf(low(170),Band(350,0f,1.1f),Band(1100,0f,.8f),Band(3200,0f,1.1f),high(4200)),
        listOf(low(95,4f),Band(260,-1.5f,1.15f),Band(1100,0f,.8f),Band(3200,0f,1.1f),high(9000,.5f)),
        listOf(low(110,-1.5f),Band(310,-2f,1.2f),Band(1200,1f,.9f),Band(2800,3.5f,1.05f),high(9700,1.5f)),
        listOf(low(140,2.5f),Band(420,1.3f,.9f),Band(1100,0f,.8f),Band(3500,-1.5f,1.05f),high(7200,-2.5f)),
        listOf(low(120,-.5f),Band(320,-1.2f,1.1f),Band(1100,0f,.8f),Band(5500,1.3f,1.05f),high(10500,3.5f)),
        listOf(low(100,3.2f),Band(280,-1f,1f),Band(850,-2.2f,.85f),Band(3500,1.8f,1.1f),high(7000,2.8f))
    )
    fun pack(bands:List<Band>):FloatArray {
        require(bands.size==5)
        return FloatArray(25) { i ->
            val b=bands[i/5]
            when(i%5) {
                0 -> b.kind.toFloat()
                1 -> b.hz.toFloat()
                2 -> b.gain
                3 -> b.q
                else -> if(b.enabled) 1f else 0f
            }
        }
    }
}
