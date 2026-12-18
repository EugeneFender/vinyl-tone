package app.vinyltone.lab

import android.content.Context
import android.graphics.*
import kotlin.math.*

/** Small ink-and-cel renderer. World: x right, y up, z toward the listener.
 * The four projected corners of each face define its perspective transform.
 * Parts have independent heights, contact shadows and an ink silhouette.
 */
class DuskRoom(ctx:Context) {
    private val backdrop=ctx.assets.open("dusk.png").use { BitmapFactory.decodeStream(it)!! }
    private val ink=0xff12152b.toInt()
    private val shadow=0xff29233c.toInt()
    private val gold=0xffffaf58.toInt()
    private val cream=0xffffebc3.toInt()
    private val coral=0xfffe6348.toInt()
    private val steel=0xff8493b2.toInt()
    private val indigo=0xff384569.toInt()
    private val blue=0xff70c4e6.toInt()
    private val timber=0xffaf5033.toInt()
    private val tops=intArrayOf(0xff454866.toInt(),0xff293852.toInt(),0xfffce1b6.toInt(),0xffa0bbd7.toInt(),0xffb65534.toInt())
    private val trims=intArrayOf(gold,blue,coral,cream,gold)
    private val names=arrayOf("300B  •  SET","KT88  •  PUSH PULL","EL84  •  CHIME","6L6  •  RESERVE","6V6  •  VELVET")
    private val p=Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG).apply {
        strokeJoin=Paint.Join.ROUND
        strokeCap=Paint.Cap.ROUND
        typeface=Typeface.create("sans-serif-medium",Typeface.BOLD)
        textAlign=Paint.Align.CENTER
    }
    private val src=Rect()
    private val dst=RectF()
    private val path=Path()
    private val mat=Matrix()
    private val quad=FloatArray(8)
    private val uv=FloatArray(8)
    private val haze=RadialGradient(0f,0f,1f, intArrayOf(0xffffdb83.toInt(),0xbaff723a.toInt(),0x00ff3412),null,Shader.TileMode.CLAMP)
    private val highlights=SweepGradient(0f,0f,intArrayOf(0x00284482,0x70415998,0x05ffbc81,0x15ffbe6a,0x96ff976e.toInt(),0x07ffa078,0x00000000,0x90242956.toInt(),0x00284482),floatArrayOf(0f,.12f,.22f,.51f,.597f,.64f,.68f,.84f,1f))
    private lateinit var c:Canvas
    private var sy=0f
    private var cy=1f
    private var pitch=.55f
    private var up=.84f
    private var skin=0
    private var accent=gold
    private var wide=false
    private var t=0f
    private var warm=0f
    private fun paint(col:Int,width:Float=0f):Paint{
        p.shader=null
        p.color=col
        p.style=if(width>0)Paint.Style.STROKE else Paint.Style.FILL
        p.strokeWidth=width
        return p
    }
    private fun line(x:Float,y:Float,u:Float,v:Float,col:Int=ink,b:Float=1f)=c.drawLine(x,y,u,v,paint(col,b))
    private fun dot(x:Float,y:Float,r:Float,col:Int,b:Float=0f)=c.drawCircle(x,y,r,paint(col,b))
    private fun rect(x:Float,y:Float,w:Float,h:Float,col:Int,r:Float=0f,b:Float=0f)=
        c.drawRoundRect(x,y,x+w,y+h,r,r,paint(col,b))
    private fun label(s:String,x:Float,y:Float,size:Float,col:Int){
        p.textSize=size
        c.drawText(s,x,y,paint(col))
    }
    private fun glow(x:Float,y:Float,w:Float,h:Float,a:Float){
        c.save()
        c.translate(x,y)
        c.scale(w,h)
        paint(cream).shader=haze
        p.alpha=(a*255).toInt().coerceIn(0,255)
        c.drawCircle(0f,0f,1f,p)
        c.restore()
    }
    private fun point(i:Int,x:Float,y:Float,z:Float){
        val a=cy*x+sy*z
        val b=cy*z-sy*x
        val distance=1f/(1-(b*up+y*pitch)/2450)
        quad[2*i]=a*distance
        quad[2*i+1]=(b*pitch-y*up)*distance
    }
    private fun surface(w:Float,h:Float){
        uv[2]=w;uv[4]=w;uv[5]=h;uv[7]=h
        mat.setPolyToPoly(uv,0,quad,0,4)
        c.save()
        c.concat(mat)
    }
    private fun top(x:Float,y:Float,z:Float,w:Float,d:Float){
        point(0,x,y,z);point(1,x+w,y,z)
        point(2,x+w,y,z+d);point(3,x,y,z+d)
        surface(w,d)
    }
    private fun front(x:Float,y:Float,z:Float,w:Float,h:Float){
        point(0,x,y+h,z);point(1,x+w,y+h,z)
        point(2,x+w,y,z);point(3,x,y,z)
        surface(w,h)
    }
    private fun side(x:Float,y:Float,z:Float,w:Float,h:Float,d:Float){
        val left=sy+x/2450>0
        val xx=if(left)x else x+w
        val back=if(left)z else z+d
        val near=if(left)z+d else z
        point(0,xx,y+h,back);point(1,xx,y+h,near)
        point(2,xx,y,near);point(3,xx,y,back)
        surface(d,h)
    }
    private fun box(x:Float,y:Float,z:Float,w:Float,h:Float,d:Float,lid:Int,face:Int,edge:Int=shadow,b:Float=2f){
        side(x,y,z,w,h,d)
        rect(0f,0f,d,h,edge)
        rect(0f,0f,d,h,ink,0f,b)
        c.restore()
        front(x,y,z+d,w,h)
        rect(0f,0f,w,h,face)
        rect(0f,0f,w,h,ink,0f,b)
        c.restore()
        top(x,y+h,z,w,d)
        rect(0f,0f,w,d,lid)
        rect(0f,0f,w,d,ink,0f,b)
        line(2f,2f,w-2f,2f,0xbaffc37f.toInt(),1.8f)
        line(1.5f,3f,1.5f,d-1,0x9dff956a.toInt(),1.5f)
        c.restore()
    }
    // Thin rim light and ink strokes on hardware edges.
    private fun grain(w:Float,h:Float){
        for(i in 0..12){
            val x=3f+(i*31f)%(w-22)
            val y=3f+(i*13f)%(h-9)
            line(x,y,x+10+i%9,y+.8f,0x64ffe095,.86f)
        }
    }
    private fun cast(x:Float,z:Float,w:Float,d:Float){
        top(x-16,0f,z-6,w+60,d+35)
        rect(8f,9f,w+33,d+15,0x5d180e32,13f)
        rect(12f,6f,w+11,d+12,0xa9131227.toInt(),6f)
        c.restore()
    }
    private fun knob(x:Float,y:Float,r:Float,bright:Boolean=true){
        dot(x+2,y+2,r+1,ink)
        dot(x,y,r,if(bright) steel else indigo)
        dot(x,y,r,ink,1.5f)
        c.drawArc(x-r+1,y-r+1,x+r-1,y+r-1,165f,132f,false,paint(if(bright) cream else steel,1.7f))
        dot(x,y,r*.74f,if(bright) 0xffbac1cc.toInt() else shadow)
        dot(x,y,r*.74f,ink,.7f)
        line(x-.16f*r,y-r*.5f,x-.31f*r,y-r*.91f,if(bright)ink else gold,1.4f)
    }
    private fun sleeve(x:Float,z:Float,size:Float,art:Bitmap?){
        cast(x,z-22,size,29f)
        // Sleeve leans against a stack of records, with a visible spine.
        for(i in 3 downTo 0){
            val l=x-i*4
            val y=size+i*2
            val f=z-i*5
            point(0,l,y,f-20);point(1,l+size,y,f-20)
            point(2,l+size,3f,f);point(3,l,3f,f)
            surface(size,size)
            val col=when(i){3->gold;2->indigo;1->coral;else->cream}
            rect(0f,0f,size,size,col)
            rect(0f,0f,size,size,ink,0f,2f)
            if(i==0){
                val s=size/160
                c.scale(s,s)
                if(art!=null){
                    dst.set(4f,4f,156f,156f)
                    c.drawBitmap(art,null,dst,paint(cream))
                } else {
                    rect(5f,5f,150f,150f,0xff242e57.toInt())
                    dot(80f,84f,54f,coral)
                    for(j in 0..10) line(21f,80f+j*5,139f,80f+j*5,0xff242e57.toInt(),.8f+j*.3f)
                    for(j in 0..20){
                        val h=12+abs(sin(j*3.3f))*34
                        rect(5f+j*7,155-h,8f,h,ink)
                        if(j%2==0) rect(7f+j*7,158-h,2f,4f,gold)
                    }
                    label("AFTERGLOW",80f,25f,18f,cream)
                    label("SIDE A    /    33 ⅓",80f,146f,6f,cream)
                }
                line(5f,2f,5f,156f,0x7ffff7ba,1.8f)
                line(9f,7f,146f,7f,0x8bffecc9.toInt(),1.2f)
            }
            c.restore()
        }
        box(x-3,0f,z,size+6,7f,7f,timber,shadow)
    }
    private fun speaker(x:Float,z:Float){
        val w=104f
        cast(x,z,w,90f)
        box(x,0f,z,w,193f,90f,0xffc57348.toInt(),timber,0xff52253a.toInt(),3f)
        top(x,193.1f,z,104f,90f)
        grain(104f,90f)
        line(2f,3f,102f,3f,cream,1.6f)
        c.restore()
        front(x,0f,z+90,w,193f)
        line(2f,2f,102f,2f,0xfff69754.toInt(),2f)
        line(2f,3f,2f,189f,0xfffd9759.toInt(),1.6f)
        rect(5f,6f,94f,180f,ink,3f)
        rect(8f,9f,88f,174f,0xff30324b.toInt(),2f)
        for(i in 0..41)line(10f+i*2,11f,10f+i*2,181f,0x5b17192c,.7f)
        for(k in 0..1){
            val r=if(k==0)24f else 41f
            val y=if(k==0)45f else 120f
            dot(52f,y,r,ink)
            dot(52f,y,r-3,indigo,2f)
            dot(52f,y,r-6,0xff262a46.toInt())
            dot(52f,y,r-8,ink,2f)
            dot(52f,y,r*.36f,ink)
            c.drawArc(52-r+4,y-r+4,52+r-4,y+r-4,185f,105f,false,paint(0xffc28a73.toInt(),1.2f))
            c.drawArc(52-r*.32f,y-r*.32f,52+r*.32f,y+r*.32f,190f,85f,false,paint(steel,1.5f))
        }
        rect(39f,168f,26f,8f,gold,1f)
        label("V • T",52f,174f,6f,ink)
        c.restore()
    }
    private fun tube(x:Float,z:Float,y:Float,h:Float,r:Float,i:Int){
        top(x-r-3,y,z-r-3,r*2+6,r*2+6)
        dot(r+3,r+3,r+3,ink)
        dot(r+3,r+3,r+1,steel,1.5f)
        c.restore()
        front(x-r,y,z,2*r,h)
        val power=warm*(.91f+.07f*sin(t*3+i)+.02f*sin(t*7-i))
        glow(r,h*.6f,2.6f*r,h*.81f,.53f*power)
        rect(0f,0f,r*2,h,0xe024203d.toInt(),r*.9f)
        rect(0f,0f,r*2,h,ink,r*.9f,1.8f)
        rect(3f,h*.18f,2*r-6,h*.62f,0xff583343.toInt(),2f)
        for(j in 0..3)line(4f,h*(.28f+j*.12f),2*r-4,h*(.28f+j*.12f),ink,1.2f)
        glow(r,h*.60f,r*1.45f,h*.53f,power)
        for(j in -1..1 step 2){
            val a=r+j*r*.25f
            line(a,h*.74f,a,h*.31f,if(power>.1f)gold else timber,2.4f)
            if(power>.25f)line(a,h*.7f,a,h*.39f,cream,1.1f)
        }
        rect(0f,h-9,2*r,9f,ink,2f)
        line(2f,h-7,2*r-3,h-7,steel,1.4f)
        line(2.7f,h*.24f,2.7f,h*.59f,0xcffff2da.toInt(),2.2f)
        line(r*2-2,h*.37f,r*2-2,h*.71f,0xaaadc9ff.toInt(),1.2f)
        c.drawArc(2f,1.8f,r*2-2,r*1.8f,195f,101f,false,paint(cream,1.6f))
        c.restore()
    }
    private fun amplifier(x:Float,z:Float,id:Int,needle:Float){
        val w=269f
        val h=if(id==2) 38f else 51f
        val frontColor=when(id){0->timber;1->steel;2->0xffb77543.toInt();3->0xff334472.toInt();else->0xff9e3349.toInt()}
        cast(x,z,w,124f)
        box(x+10,0f,z+10,w-20,9f,110f,ink,ink)
        box(x,8f,z,w,h,124f,indigo,frontColor,shadow,2.6f)
        val y=h+8
        top(x,y,z,w,124f)
        for(i in 0..16)line(13f+i*15,63f,13f+i*15,115f,ink,2f)
        if(warm>.01f)glow(135f,90f,158f,55f,warm*.54f)
        line(2f,121f,w-1,121f,cream,1.6f)
        c.restore()
        val count=if(id==4)1 else if(id==1 || id==3)3 else 2
        val spacing=230f/count
        for(i in 0 until count){
            val a=x+24+i*spacing
            val hh=if(id==4)66f else 52f
            box(a,y,z+7,spacing-10,hh,51f,if(id==4)frontColor else indigo,shadow,ink)
            front(a,y,z+58,spacing-10,hh)
            for(j in 0..3)line(5f+j*3,5f,5f+j*3,hh-4,indigo,1.5f)
            line(4f,2f,spacing-14,2f,steel,1f)
            c.restore()
        }
        val n=when(id){0,4->2;2->5;else->4}
        for(i in 0 until n) tube(x+44+i*181f/(n-1),z+86,y,
            if(id==2)48f else if(n==2) 84f else 70f,if(n==2)21f else if(n==5)12f else 16f,i)
        if(id==0)for(i in 0..1)tube(x+112+i*44,z+97,y,44f,10f,4+i)
        front(x,8f,z+124,w,h)
        rect(4f,4f,w-8,h-8,if(id==4)cream else frontColor,1f)
        line(1f,1f,w-1,1f,cream,1.8f)
        line(0f,h-3,w,h-3,0x730d1029,2.5f)
        for(i in 0..1) for(j in 0..1)dot(8f+i*(w-16),7f+j*(h-14),1.6f,ink)
        knob(36f,h/2,h*.29f,id!=1)
        knob(w-36,h/2,h*.29f,id!=1)
        if(id==3){
            rect(100f,8f,69f,35f,ink,4f)
            rect(104f,11f,61f,28f,gold,2f)
            for(j in 0..12)line(109f+j*4,15f,109f+j*4,18f,ink,.8f)
            line(134f,38f,111+needle*45,18f,ink,1.6f)
        }else{
            rect(73f,h*.24f,123f,h*.52f,ink,3f)
            label(names[id],134.5f,h*.5f+3,8f,cream)
        }
        dot(211f,h*.5f,4f,ink)
        dot(211f,h*.5f,2.5f,if(warm>.2)coral else shadow)
        c.restore()
    }
    var empty=false
    private fun player(x:Float,z:Float,vinyl:Bitmap,art:Bitmap?,picture:Boolean,angle:Float,arm:Float){
        val w=385f
        val d=264f
        val y=53f
        val wood=skin==4
        val frontCol=when(skin){0->indigo;1->shadow;2->0xffe8af84.toInt();3->steel;else->0xff8c3430.toInt()}
        cast(x,z,w,d)
        for(a in 0..1) box(x+21+a*297,0f,z+193,45f,14f,48f,ink,shadow)
        box(x,11f,z,w,42f,d,tops[skin],frontCol,shadow,3.1f)
        front(x,11f,z+d,w,42f)
        line(0f,2f,w,2f,cream,1.7f)
        line(0f,34f,w,34f,ink,3f)
        if(wood) for(i in 0..15)line(9f+i*21,8f+i%6*4,50f+i*21,7f+i%6*4,0x89e99752.toInt(),1.4f)
        rect(14f,8f,92f,19f,ink,2f)
        label("VINYL TONE",60f,21f,10f,cream)
        for(i in 0..11)line(204f+i*6,11f,201f+i*6,25f,ink,2f)
        for(i in 0..2){
            rect(310f+18*i,12f,15f,10f,ink,1f)
            rect(311f+18*i,13f,12f,6f,if(i==0)accent else steel,1f)
        }
        c.restore()
        top(x,y,z,w,d)
        rect(5f,5f,w-10,d-10,ink,3f,1.4f)
        if(wood)for(i in 0..31) line(9f,10f+i*7.8f,376f,11f+i*7.8f,0x46ffbf6b,1.4f)
        for(i in 0..1)for(j in 0..1) dot(12f+i*361,12f+j*240,2f,ink)
        // Soft shadow of the suspended cartridge, indicator and pitch markings.
        dot(141f,131f,126f,0x5e090a26)
        if(!wood) grain(w,d)
        for(i in 0..3) line(287f+i*6,36f,287f+i*6,156f,ink,1.5f)
        rect(356f,95f,11f,98f,ink,4f)
        rect(352f,129f,19f,13f,steel,2f)
        line(353f,134f,370f,134f,cream,1.4f)
        for(i in 0..12)line(349f,97f+i*8,352f,97f+i*8,ink,.9f)
        if(skin==2 || skin==3){
            rect(282f,210f,27f,29f,ink,2f)
            rect(284f,211f,23f,23f,accent,2f)
        }else knob(291f,225f,16f,skin!=1)
        knob(351f,226f,18f,skin!=1)
        dot(324f,226f,4f,if(arm>.2f)coral else ink)
        dot(146f,137f,127f,0x910c1228.toInt())
        c.restore()
        val cx=x+141
        val cz=z+131
        // Stacked rim, rotating pigment and a stationary specular reflection.
        for(i in 0..5){
            top(cx-126,y+2+i*2,cz-126,252f,252f)
            dot(126f,126f,124f,if(i==1 || i==4)steel else ink)
            c.restore()
        }
        top(cx-126,y+14,cz-126,252f,252f)
        c.translate(126f,126f)
        dot(0f,0f,123f,ink)
        dot(0f,0f,122f,cream,1.2f)
        for(i in 0..95){
            c.rotate(3.75f)
            line(0f,117f,0f,120f,steel,1.3f)
        }
        if(!empty){
        c.scale(Surface.scale,Surface.scale)
        c.save()
        c.rotate(angle)
        dst.set(-116f,-116f,116f,116f)
        c.drawBitmap(vinyl,null,dst,paint(cream))
        if(art!=null && picture){
            c.save()
            path.reset();path.addCircle(0f,0f,114f,Path.Direction.CW)
            c.clipPath(path)
            c.drawBitmap(art,null,dst,paint(cream))
            c.restore()
        }
        c.restore()
        paint(cream).shader=highlights
        c.drawCircle(0f,0f,115f,p)
        for(i in 0..4){
            val r=52f+i*14
            dot(0f,0f,r,0x73b3beee,1f)
            c.drawArc(-r,-r,r,r,192f,29f,false,paint(0x99ffcc89.toInt(),1.7f))
        }
        c.save()
        c.rotate(angle)
        dot(0f,0f,37f,ink)
        dot(0f,0f,35f,accent)
        if(art!=null){
            path.reset();path.addCircle(0f,0f,34f,Path.Direction.CW)
            c.clipPath(path)
            dst.set(-34f,-34f,34f,34f)
            c.drawBitmap(art,null,dst,paint(cream))
        } else {
            dot(0f,0f,30f,ink,1f)
            label("STEREO",0f,-12f,8f,ink)
            label(Surface.speed,0f,16f,7f,ink)
        }
        c.restore()
        }
        knob(0f,0f,4f)
        c.restore()
        val a=x+326
        val b=z+49
        for(i in 0..3){
            top(a-28,y+i*6,b-28,56f,56f)
            dot(28f,28f,27f,if(i==2)steel else ink)
            c.restore()
        }
        for(i in 0..1){
            top(a-40+i*4,y+2+i*25,b-40,80f,245f)
            c.translate(40f,40f)
            c.rotate(3+arm*(32+22*(1-Surface.scale)))
            path.reset()
            path.moveTo(0f,-24f)
            if(wood || skin==0) path.cubicTo(1f,60f,14f,88f,-12f,152f) else path.lineTo(-12f,152f)
            if(i==0) c.drawPath(path,paint(0x940f132b.toInt(),13f))
            else {
                c.drawPath(path,paint(ink,11f))
                c.drawPath(path,paint(if(wood)gold else steel,6.5f))
                c.drawPath(path,paint(cream,2.4f))
                rect(-13f,-36f,26f,24f,ink,3f)
                line(-12f,-30f,12f,-30f,steel,3f)
                knob(0f,0f,16f)
                c.translate(-11f,146f);c.rotate(14f)
                rect(-11f,-8f,22f,29f,ink,3f)
                rect(-8f,-6f,16f,14f,indigo,2f)
                rect(-7f,11f,14f,7f,coral,1f)
                line(5f,0f,21f,-6f,cream,2f)
            }
            c.restore()
        }
    }

    fun draw(canvas:Canvas,finish:Int,model:Int,vinyl:Bitmap,art:Bitmap?,picture:Boolean,
        angle:Float,arm:Float,heat:Float,needle:Float,time:Long,yaw:Float,tilt:Float,zoom:Float){
        c=canvas
        t=(time%62832)*.001f
        skin=finish
        accent=trims[skin]
        warm=if(model==0)0f else heat
        val w=c.width.toFloat()
        val h=c.height.toFloat()
        wide=w>h*1.26f
        val ratio=w/h
        val seam=h*(if(wide) .462f else .44f)
        val cut=(.549f*backdrop.height).toInt()
        val width=max(w,backdrop.width*seam/cut)
        val l=(w-width)*.5f+yaw*w*.025f
        val extra=w*.032f
        src.set(0,0,backdrop.width,cut)
        dst.set(l-extra,0f,l+width+extra,seam+1)
        c.drawBitmap(backdrop,src,dst,paint(cream))
        src.set(0,cut,backdrop.width,backdrop.height)
        dst.set(l-extra,seam,l+width+extra,h)
        c.drawBitmap(backdrop,src,dst,p)
        // Amber motes in the window light. The backdrop and specular light stay still.
        for(i in 0..30){
            val x=w*(.5f+.48f*sin(17.7f*i)+.012f*sin(t*.4f+i))
            val y=h*(.07f+.51f*((i*73%103)/103f)+.009f*cos(t*.7f+i))
            val radius=(w+h)*.00056f*(1+.35f*sin(t+i))
            dot(x,y,radius,0x9fffdd9d.toInt())
        }
        if(skin==1)c.drawColor(0x35142b66)
        if(skin==2)c.drawColor(0x1fffca8e)
        if(skin==4)c.drawColor(0x1fe05a19)
        val azimuth=yaw*.40f-.07f
        sy=sin(azimuth)
        cy=cos(azimuth)
        pitch=(tilt-.61f)*.75f+(if(wide).45f else .6f)
        up=sqrt(1-pitch*pitch)
        val scale=if(wide) min(w/965f,h/460f) else min(w/510f,h/790f)
        c.save()
        c.translate(w*.5f,h*(if(wide).67f else if(ratio<.6f).68f else .65f))
        c.scale(scale*zoom,scale*zoom)
        if(wide){
            speaker(-460f,-109f)
            speaker(354f,-109f)
            sleeve(15f,-144f,161f,art)
            amplifier(68f,-13f,(model-1).coerceIn(0,4),needle)
            player(-341f,-75f,vinyl,art,picture,angle,arm)
        }else{
            sleeve(-198f,-182f,162f,art)
            amplifier(-37f,-214f,(model-1).coerceIn(0,4),needle)
            player(-187f,0f,vinyl,art,picture,angle,arm)
        }
        c.restore()
    }
}
