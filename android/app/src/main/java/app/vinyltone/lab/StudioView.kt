package app.vinyltone.lab

import android.animation.ValueAnimator
import android.content.Context
import android.graphics.*
import android.os.SystemClock
import android.view.*
import kotlin.math.*
import kotlin.random.Random

private val finishes=listOf("anodized","powder","porcelain","brushed","walnut")
private val amps=listOf("single-ended","push-pull","chime","headroom","velvet")
private val colors=intArrayOf(0x141518,0x78152a,0xc76a16,0x136853,0x214caf,0xcfc4b0,0x843e87,
    0x126985,0x633493,0xffbc64,0x38548b,0x15907d,0xad2739,0xc67e31,0x59576a,0xe6daca,0x99b1b9)
private fun rgb(n:Int)=n or Color.BLACK
private fun Context.texture(name:String):Bitmap = assets.open("$name.jpg").use {
    BitmapFactory.decodeStream(it,null,BitmapFactory.Options().apply { inSampleSize=2 })!!
}

class StudioView(context:Context):View(context) {
    var onEject:()->Unit={}
    var hasRecord=false
    var empty=false
    private var flip=false
    private var exchangeStart=-1000L
    fun exchange(turn:Boolean,remove:Boolean){
        flip=turn
        empty=remove
        hasRecord=!remove
        exchangeStart=SystemClock.uptimeMillis()
        invalidate()
    }
    var skin=0
    var disc=0
    var model=1
    var active=false
    var art:Bitmap?=null
    var room=false
    var ampOnly=false
    var onDisc:()->Unit={}
    var onArm:(Boolean)->Unit={}
    private val tubes=arrayOf(intArrayOf(137,263),intArrayOf(122,174,226,278),
        intArrayOf(137,179,222,263),intArrayOf(122,176,224,280),intArrayOf(123,276))
    private var face:Bitmap?=null
    private var vinyl:Bitmap?=null
    private var lastFace=-1
    private var lastDisc=-1
    private var lastAmp=-1
    private var chassis:Bitmap?=null
    private var studio:DuskRoom?=null
    private var angle=0f
    private var arm=0f
    private var speed=0f
    private var heat=0f
    var ampEnabled=true
    private var needle=0f
    private var time=0L
    private val pen=Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    private val rect=RectF()
    private val path=Path()
    private val metal=LinearGradient(-14f,-5f,12f,12f,intArrayOf(rgb(0x272728),Color.WHITE,rgb(0x898d92),rgb(0x303235),rgb(0xd7dce0)),null,Shader.TileMode.CLAMP)
    private val light=SweepGradient(0f,0f,intArrayOf(0x00ffffff,0x44ffffff,0x02ffffff,0x65000000,0x00ffffff,0x32ffffff,0x00ffffff,0x66000000,0x00ffffff),null)
    private val glow=RadialGradient(0f,0f,1f,intArrayOf(0xffffdc89.toInt(),0xceff7327.toInt(),0x00ff4910),null,Shader.TileMode.CLAMP)
    private fun paint(color:Int,stroke:Float=0f):Paint {
        pen.shader=null
        pen.color=color
        pen.style=if(stroke==0f) Paint.Style.FILL else Paint.Style.STROKE
        pen.strokeWidth=stroke
        return pen
    }
    private fun Canvas.photo(bitmap:Bitmap,l:Float,t:Float,r:Float,b:Float){
        rect.set(l,t,r,b)
        drawBitmap(bitmap,null,rect,paint(Color.WHITE))
    }
    private fun Canvas.knob(x:Float,y:Float,r:Float){
        save()
        translate(x,y)
        drawCircle(1f,3f,r+1,paint(0x99000000.toInt()))
        paint(Color.WHITE).shader=metal
        drawCircle(0f,0f,r,pen)
        drawCircle(0f,0f,r*.83f,paint(0x89000000.toInt(),.8f))
        restore()
    }
    private fun record():Bitmap {
        val bitmap=Bitmap.createBitmap(640,640,Bitmap.Config.ARGB_8888)
        val c=Canvas(bitmap)
        c.translate(320f,320f)
        c.scale(2.5f,2.5f)
        val random=Random(77)
        val base=rgb(colors[disc])
        c.drawCircle(0f,0f,127f,paint(base))
        path.reset()
        path.addCircle(0f,0f,126f,Path.Direction.CW)
        c.clipPath(path)
        when(disc){
            7,11->c.drawCircle(0f,0f,91f,paint(if(disc==7) rgb(0x06abbc) else rgb(0xf29a50)))
            8,9->repeat(470) {
                c.drawCircle(random.nextFloat()*256-128,random.nextFloat()*256-128,
                    random.nextFloat()*(if(disc==8) 1.2f else 4f),
                    paint(if(disc==8) 0x99ffe8d6.toInt() else if(it%2==0) rgb(0x242534) else rgb(0xc0295b)))
            }
            10,14->repeat(100) {
                val u=random.nextFloat()*260-130
                path.reset()
                path.moveTo(-128f,u)
                path.cubicTo(-45f,u-130,25f,u+110,128f,u-10)
                c.drawPath(path,paint(0x24ffffff,random.nextFloat()*3+.1f))
            }
            12->c.drawRect(0f,-128f,128f,128f,paint(rgb(0xf4c397)))
            13->repeat(16) { c.rotate(22.5f); c.drawCircle(0f,88f,35f,paint(0x59ffedb1)) }
            16->repeat(18) { c.drawCircle(0f,0f,40f+it*5,paint(0x4cffffff,1f)) }
        }
        for(i in 0..182) {
            val r=41f+i*.45f
            c.drawCircle(0f,0f,r,paint(if(i%37<3) 0x90000000.toInt() else if(i%2==0) 0x43ffffff else 0x67000000,.22f))
        }
        return bitmap
    }
    private fun Canvas.deck(){
        if(lastFace!=skin){ face=context.texture(finishes[skin]); lastFace=skin }
        if(lastDisc!=disc){ vinyl=record(); lastDisc=disc }
        save()
        rect.set(1f,1f,399f,289f)
        path.reset()
        path.addRoundRect(rect,if(skin==2)28f else 10f,if(skin==2)28f else 10f,Path.Direction.CW)
        clipPath(path)
        photo(face!!,0f,0f,400f,290f)
        if(skin==0 || skin==1) drawColor(0x4005080b)
        drawPath(path,paint(0x89ffffff.toInt(),2f))
        restore()
        save()
        translate(151f,145f)
        drawCircle(1f,4f,140f,paint(0x8f000000.toInt()))
        drawCircle(0f,0f,139f,paint(rgb(if(skin==2)0x4a4640 else 0x17191a)))
        drawCircle(0f,0f,136f,paint(rgb(if(skin==4)0xd5a86a else 0xb4babd),2f))
        if(skin!=2) for(i in 0..119){
            rotate(3f)
            drawRect(-.8f,131f,.8f,134f,paint(0xafffffff.toInt()))
        }
        val t=if(ValueAnimator.areAnimatorsEnabled())((SystemClock.uptimeMillis()-exchangeStart)/(if(empty)420f else 760f)).coerceIn(0f,1f) else 1f
        if(t<1)postInvalidateOnAnimation()
        val phase=(1-cos(t*PI))*.5
        val rise=(if(empty) phase else sin(phase*PI)).toFloat()
        if(!empty || t<1){
        saveLayerAlpha(-160f,-330f,160f,160f,if(flip)255 else (255*(1-rise*rise)).toInt())
        translate(0f,-rise*(if(flip)16f else 168f))
        scale(if(flip)abs(cos(phase*PI)).toFloat() else 1+rise*.04f,1+rise*.04f)
        save()
        scale(Surface.scale,Surface.scale)
        rotate(angle)
        photo(vinyl!!,-128f,-128f,128f,128f)
        if(disc==7) repeat(12) { i->
            val a=i*2.4+angle*.012
            drawCircle(cos(a).toFloat()*81,sin(a).toFloat()*81,2f+i%3,paint(0x91ccffff.toInt()))
        }
        val r=if(disc==13) 121f else 38f
        drawCircle(0f,0f,39f,paint(rgb(0x111214)))
        drawCircle(0f,0f,37f,paint(rgb(0xeea35a)))
        if(art!=null){
            path.reset()
            path.addCircle(0f,0f,r,Path.Direction.CW)
            clipPath(path)
            photo(art!!,-r,-r,r,r)
        } else {
            pen.textAlign=Paint.Align.CENTER
            pen.textSize=8f
            pen.isFakeBoldText=true
            drawText("VINYL TONE",0f,-13f,paint(rgb(0x342419)))
            pen.textSize=5f
            drawText(Surface.speed+"     STEREO",0f,16f,pen)
            pen.isFakeBoldText=false
        }
        restore()
        paint(Color.WHITE).shader=light
        drawCircle(0f,0f,128f*Surface.scale,pen)
        if(Surface.brush>=0){
            save()
            scale(Surface.scale,Surface.scale)
            rotate(360f*Surface.brush)
            drawRoundRect(40f,-5f,126f,6f,3f,3f,paint(rgb(0x201c18)))
            drawRoundRect(42f,-6f,124f,1f,3f,3f,paint(rgb(0xd9ad74)))
            restore()
        }
        restore()
        }
        knob(0f,0f,4f)
        restore()
        val x=if(skin==2) 351f else 337f
        knob(x,60f,31f)
        save()
        translate(x,60f)
        rotate(arm*(32+22*(1-Surface.scale))+3)
        path.reset()
        path.moveTo(0f,-28f)
        if(skin==0 || skin==4) path.cubicTo(0f,90f,17f,100f,-9f,167f) else path.lineTo(-9f,167f)
        save()
        translate(4f,6f)
        drawPath(path,paint(0x77000000,10f))
        restore()
        drawPath(path,paint(rgb(0x242426),10f))
        drawPath(path,paint(rgb(if(skin==4)0xcc9855 else 0xb6bfc2),7f))
        drawPath(path,paint(0xafffffff.toInt(),2f))
        drawRoundRect(-12f,-40f,12f,-17f,3f,3f,paint(rgb(0x232529)))
        drawRect(-12f,-26f,12f,-23f,paint(rgb(0xb5af9f)))
        knob(0f,0f,13f)
        translate(-9f,160f)
        rotate(17f)
        drawRoundRect(-10f,-9f,10f,18f,3f,3f,paint(rgb(0x1c1c21)))
        drawRect(-8f,9f,8f,17f,paint(rgb(0xed9342)))
        restore()
        if(skin==1 || skin==3) {
            drawRect(365f,120f,369f,229f,paint(rgb(0x121316)))
            drawRect(357f,168f,377f,178f,paint(rgb(0xb5bdc0)))
        }
        if(skin==4 || skin==0) knob(363f,256f,18f)
        else drawRoundRect(332f,247f,378f,269f,5f,5f,paint(rgb(0x262729)))
        drawCircle(311f,258f,4f,paint(rgb(if(active)0xff9640 else 0x683534)))
    }
    private fun Canvas.amplifier(){
        val id=(model-1).coerceIn(0,4)
        if(id!=lastAmp){ chassis=context.texture(amps[id]); lastAmp=id }
        photo(chassis!!,0f,0f,400f,133f)
        if(heat>0f){
            val xs=tubes[id]
            for(x in xs){
                save()
                translate(x.toFloat(),49f)
                scale(13f,24f)
                paint(Color.WHITE).shader=glow
                pen.alpha=(heat*(181+8*sin(time*.005+x))).toInt()
                drawCircle(0f,0f,1f,pen)
                restore()
            }
        }
        if(id==3 && model>0){
            save()
            translate(200f,108f)
            rotate(-34+needle*68)
            drawLine(0f,0f,0f,-20f,paint(rgb(0x49251e),1f))
            restore()
        }
    }
    private var tilt=.61f
    private var yaw=0f
    private var zoom=1f
    private fun Canvas.scene(){
        if(lastDisc!=disc){ vinyl=record(); lastDisc=disc }
        val renderer=studio ?: DuskRoom(context).also { studio=it }
        renderer.empty=empty
        renderer.draw(this,skin,model,vinyl!!,art,disc==13,angle,arm,heat,needle,if(ValueAnimator.areAnimatorsEnabled())time else 0L,yaw,tilt,zoom)
    }
    private var dragging=false
    private var lastX=0f
    private var lastY=0f
    private val pinch=ScaleGestureDetector(context,object:ScaleGestureDetector.SimpleOnScaleGestureListener(){
        override fun onScale(d:ScaleGestureDetector):Boolean{ zoom=(zoom*d.scaleFactor).coerceIn(.65f,2.8f); invalidate(); return true }
    })
    private fun factor()=min(width/400f,height/(if(ampOnly)133f else 290f))
    override fun onTouchEvent(e:MotionEvent):Boolean {
        if(ampOnly) return false
        if(room) pinch.onTouchEvent(e)
        val x=(e.x-width*.5f)/factor()+200
        val y=(e.y-height*.5f)/factor()+145
        when(e.actionMasked){
            MotionEvent.ACTION_DOWN->{
                lastX=x;lastY=y
                dragging=!room && x>(if(active) 210f else 306f) && y in 68f..248f
                if(dragging || room || (hasRecord && hypot(x-151,y-145)<125)) parent.requestDisallowInterceptTouchEvent(true)
            }
            MotionEvent.ACTION_MOVE->{
                if(room){
                    yaw=(yaw+(x-lastX)/210).coerceIn(-1f,1f)
                    tilt=(tilt+(y-lastY)/420).coerceIn(.34f,.86f)
                    lastX=x;lastY=y
                    invalidate()
                } else if(dragging) { arm=((334-x)/99).coerceIn(0f,1f); invalidate() }
            }
            MotionEvent.ACTION_UP->{
                if(!room && !dragging && hasRecord && hypot(lastX-151,lastY-145)<125 && lastY-y>65 && abs(x-lastX)<lastY-y)onEject()
                else if(dragging) onArm(arm>.45f)
                else if(!room && hypot(x-151,y-145)<130) performClick()
                else if(!room && y>230 && x>298) onArm(!active)
                dragging=false
            }
            MotionEvent.ACTION_CANCEL->dragging=false
        }
        return true
    }
    override fun performClick():Boolean {super.performClick();onDisc();return true}
    override fun onMeasure(w:Int,h:Int){
        val size=MeasureSpec.getSize(w)
        val natural=size*(if(ampOnly)133 else 290)/400
        setMeasuredDimension(size,if(room) MeasureSpec.getSize(h) else resolveSize(natural,h))
    }
    override fun onDraw(canvas:Canvas) {
        val now=SystemClock.uptimeMillis()
        val elapsed=(now-time).coerceAtLeast(0L)/1000f
        val dt=(now-time).coerceIn(0L,80L)/1000f
        time=now
        val motion=ValueAnimator.areAnimatorsEnabled()
        val target=if(active) 1f else 0f
        speed+=((target-speed).coerceIn(-dt,dt))
        if(motion) angle=if(Lab.demo) Lab.turn else (angle+elapsed*Lab.groove.degrees*speed)%360
        if(!dragging){
            if(!motion) arm=target
            else if(!active || speed>.45f) arm+=(target-arm).coerceIn(-2*dt,2*dt)
        }
        val level=Lab.reading?.rms?.get(2) ?: 0f
        val warm=if(model==0 || !ampEnabled) 0f else target
        heat=if(!motion) warm else heat+(warm-heat).coerceIn(-dt*.7f,dt*.55f)
        needle+=(sqrt(level*3).coerceIn(0f,1f)-needle)*.32f
        canvas.save()
        if(room) canvas.scene() else {
            val scale=factor()
            canvas.translate((width-400*scale)/2,(height-(if(ampOnly)133 else 290)*scale)/2)
            canvas.scale(scale,scale)
            if(ampOnly) canvas.amplifier() else canvas.deck()
        }
        canvas.restore()
        if(motion && (active || speed>0 || arm>0 || heat>0) && isShown && windowVisibility==VISIBLE)
            postInvalidateDelayed(if(ampOnly) 55 else 33)
    }
}
