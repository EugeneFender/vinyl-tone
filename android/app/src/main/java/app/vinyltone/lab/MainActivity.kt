package app.vinyltone.lab

import android.app.Activity
import android.content.*
import android.graphics.*
import android.graphics.drawable.GradientDrawable
import android.media.audiofx.AudioEffect
import android.media.audiofx.Equalizer
import android.media.audiofx.DynamicsProcessing
import android.os.*
import android.view.*
import android.widget.*
import java.util.Locale
import kotlin.math.*

class MainActivity : Activity() {
    private val amber get()=listOf(0xfff2b675,0xff8fdec7,0xffffac96,0xffc1d6e7,0xffe1c485)[skin].toInt()
    private val wide get()=resources.configuration.let { it.screenWidthDp>it.screenHeightDp && it.screenWidthDp>580 }
    private val pale = Color.rgb(245,239,228)
    private val muted = Color.rgb(174,177,178)
    private lateinit var body: LinearLayout
    private lateinit var status: TextView
    private lateinit var input: TextView
    private lateinit var output: TextView
    private lateinit var demo: Button
    private lateinit var session: TextView
    private lateinit var apply: Button
    private lateinit var live: PowerSwitch
    private lateinit var response: TextView
    private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()
    @Volatile private var revision = 0
    private var applied = false
    private var liveSettings: Settings? = null
    private var liveMode = false
    private val main = Handler(Looper.getMainLooper())
    private val sessions = linkedMapOf<Int,String>()
    private var effect: AudioEffect? = null
    private var restore: (() -> Unit)? = null
    private var activeId = 0
    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val id = intent.getIntExtra(AudioEffect.EXTRA_AUDIO_SESSION,0)
            val pkg = intent.getStringExtra(AudioEffect.EXTRA_PACKAGE_NAME) ?: return
            if (id <= 0 || pkg == packageName || pkg.isBlank()) return
            if (intent.action == AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION) {
                sessions[id] = pkg.take(90)
            } else if (intent.action == AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION) {
                if (activeId == id) disconnect()
                sessions.remove(id)
            }
            updateSession()
        }
    }
    private fun selectedId()=if(effect!=null) activeId else focusSource.takeIf { sessions.containsKey(it) } ?: sessions.keys.lastOrNull()
    private fun effectLabel() = when(val current=effect) {
        is DynamicsProcessing -> "EQ × 10"
        is Equalizer -> "EQ × ${current.numberOfBands}"
        else -> "EQ"
    }
    private fun updateSession() {
        val id = selectedId()
        session.text = if(id==null) t("waiting") else "${sessions[id]}  ·  #$id" +
            if(!applied) "" else "\n${t("enabled")} · ${effectLabel()}"
        media.preferred=sessions[id]
        apply.isEnabled=id!=null && !liveMode
        apply.text=if(effect==null) t("test") else t("restore")
        refresh()
    }
    private var visible = false
    private var surfaceToken: android.media.session.MediaSession.Token? = null
    private fun surface(token: android.media.session.MediaSession.Token?) {
        if (surfaceToken == token) return
        val intent = Intent(this,SurfaceService::class.java)
        surfaceToken = token
        if (token == null) stopService(intent)
        else runCatching { startForegroundService(intent.putExtra("token",token)) }
            .onFailure { SurfaceService.failed = true }
    }
    private fun disconnect() {
        surface(null)
        SurfaceService.failed = false
        SurfaceService.muted = false
        revision++
        liveSettings = null
        liveMode = false
        applied = false
        response.text = ""
        runCatching { restore?.invoke() }
        restore = null
        runCatching { effect?.release() }
        effect = null
        activeId = 0
    }
    private fun refreshCurve() {
        val eq = effect ?: return
        if (!liveMode) return
        val settings = Lab.settings.copy(noise=0f,bypass=false)
        if (liveSettings == settings) return
        liveSettings = settings
        val serial = ++revision
        response.text = t("measuring")
        val hz = try {
            if (eq is DynamicsProcessing) SessionDynamics.centers else (eq as Equalizer).let { basic ->
                IntArray(basic.numberOfBands.toInt()) { basic.getCenterFreq(it.toShort())/1000 }
            }
                .also { check(it.isNotEmpty()) }
        } catch (e: Exception) { failCurve(e); return }
        worker.execute {
            if (serial != revision) return@execute
            val result = runCatching { ToneCurve.measure(settings,hz) }
            main.post {
                if (serial != revision || effect !== eq) return@post
                try {
                    val gains = result.getOrThrow()
                    check(eq.hasControl()) { "EQ busy" }
                    val levels = if (eq is DynamicsProcessing) {
                        SessionDynamics.applyProfile(eq,gains)
                    } else {
                        eq as Equalizer
                        val range = eq.bandLevelRange
                        val actual = FloatArray(gains.size) { i ->
                            val value = gains[i].coerceIn(range[0].toInt(),range[1].toInt()).toShort()
                            eq.setBandLevel(i.toShort(),value)
                            val level = eq.getBandLevel(i.toShort())
                            check(abs(level-value) <= 50) { "EQ ×" }
                            level/100f
                        }
                        check(eq.setEnabled(true) == AudioEffect.SUCCESS && eq.enabled)
                        actual
                    }
                    val rows = levels.indices.map { i ->
                        String.format(Locale.US,"%d Hz   %.1f dB",hz[i],levels[i])
                    }
                    applied = true
                    response.text = rows.joinToString("\n")
                    updateSession()
                } catch (e: Exception) { failCurve(e) }
            }
        }
    }
    private fun failCurve(e: Exception) {
        val retry = effect is DynamicsProcessing && sessions.containsKey(activeId)
        if (retry) focusSource = activeId
        disconnect()
        if (retry) {
            android.util.Log.w("VinylTone","DynamicsProcessing unavailable, retrying EQ",e)
            toggleEffect(true, false)
            return
        }
        updateSession()
        response.text = "${t("error")} · ${e.message}"
    }
    private fun toggleEffect(profile: Boolean = false, tryDynamics: Boolean = true) {
        if (effect != null) { disconnect(); updateSession(); return }
        val id = selectedId() ?: return
        try {
            if (profile) Lab.settings=Lab.settings.copy(bypass=false)
            if (profile && tryDynamics) {
                val fx = runCatching { SessionDynamics.open(id) }
                    .onFailure { android.util.Log.w("VinylTone","Using basic EQ",it) }.getOrNull()
                if (fx != null) {
                    effect = fx
                    activeId = id
                    restore = { if (fx.hasControl()) fx.enabled = false }
                    liveMode = true
                    updateSession()
                    return
                }
            }
            val eq = Equalizer(0,id)
            effect = eq
            activeId = id
            check(eq.hasControl()) { "EQ busy" }
            val old = eq.properties
            val enabled = eq.enabled
            restore = { if (eq.hasControl()) { eq.properties = old; eq.enabled = enabled } }
            if (profile) {
                liveMode = true
                updateSession()
                refreshCurve()
                return
            }
            val bands = (0 until eq.numberOfBands.toInt()).map { it.toShort() }
                .filter { eq.getCenterFreq(it) >= 2_000_000 }
            check(bands.isNotEmpty()) { "EQ < 2 kHz" }
            val cut = max(-1000,eq.bandLevelRange[0].toInt()).toShort()
            for (band in bands) eq.setBandLevel(band,cut)
            check(eq.setEnabled(true) == AudioEffect.SUCCESS && eq.enabled && bands.all { eq.getBandLevel(it) == cut })
            applied = true
            updateSession()
        } catch (e: Exception) {
            disconnect()
            updateSession()
            session.text = "${t("error")} · ${e.message ?: e.javaClass.simpleName}"
        }
    }

    private fun dp(size: Int) = (size*resources.displayMetrics.density).roundToInt()
    private fun LinearLayout.put(v: View, weight: Float = 0f, gap: Int = 0) {
        val p = LinearLayout.LayoutParams(if (weight > 0) 0 else -1, -2, weight)
        p.marginStart = dp(gap)
        addView(v,p)
    }
    private fun bg(color: Int) = GradientDrawable().apply { cornerRadius = dp(15).toFloat(); setColor(color) }
    private fun label(title: String, size: Int = 14, color: Int = pale) = TextView(this).apply {
        text = title
        textSize = size.toFloat()
        setTextColor(color)
        setPadding(0,dp(3),0,dp(3))
    }
    private fun button(title: String, action: () -> Unit) = Button(this).apply {
        text = title
        isAllCaps = false
        textSize = 13f
        minWidth = 0
        setTextColor(amber)
        minHeight=dp(44)
        setPadding(dp(6),dp(2),dp(6),dp(2))
        background=android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x35ffffff),
            bg(Color.rgb(37,39,42)),null)
        setOnClickListener { action() }
    }
    // Match the Apple control, including the selected half and each finish's contrast.
    private inner class PowerSwitch(subject:String, initial:Boolean, change:(Boolean)->Unit) :
        LinearLayout(this@MainActivity) {
        private var current:Boolean?=null
        private val accent = intArrayOf(0xffb866,0x83e7d3,0xa13f34,0x245669,0xe8cc98)[skin]
        private val ink = intArrayOf(0x26170a,0x10251f,0xfffaf5,0xf7fcff,0x302011)[skin]
        private fun pill(rgb:Int) = bg(rgb or Color.BLACK).apply { cornerRadius=dp(25).toFloat() }
        init {
            gravity=Gravity.CENTER
            val rail=LinearLayout(context).apply {
                background=pill(0x25272a)
                setPadding(dp(3),dp(3),dp(3),dp(3))
            }
            addView(rail)
            for (on in listOf(false,true)) {
                val title=t(if(on) "enable" else "disable")
                val key=button(title) {
                    if (current != on) change(on)
                }.apply {
                    tag="$subject/$on"
                    contentDescription=t(subject)+", "+title
                    setPadding(0,0,0,0)
                    setSingleLine()
                    setAutoSizeTextTypeUniformWithConfiguration(10,13,1,android.util.TypedValue.COMPLEX_UNIT_SP)
                    typeface=Typeface.DEFAULT_BOLD
                }
                rail.addView(key,dp(61),dp(44))
            }
            update(initial,true)
        }
        fun update(on:Boolean, available:Boolean) {
            val changed=current!=on
            current=on
            alpha=if(available) 1f else .52f
            val rail=getChildAt(0) as LinearLayout
            for(i in 0..1) {
                val key=rail.getChildAt(i) as Button
                val selected=on==(i==1)
                key.isEnabled=available
                if (!changed) continue
                key.isSelected=selected
                key.background=if(selected) pill(if(on) accent else 0x54575d) else bg(Color.TRANSPARENT)
                key.setTextColor(if(!selected) 0xffc3c5c9.toInt() else if(on) ink or Color.BLACK else Color.WHITE)
            }
        }
    }
    private fun panel(name: String): LinearLayout {
        val panel = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = bg(Color.rgb(33,36,39))
            setPadding(dp(15),dp(11),dp(15),dp(11))
            put(label(name,12,amber).apply { letterSpacing = .11f })
        }
        body.put(panel)
        (panel.layoutParams as LinearLayout.LayoutParams).topMargin = dp(12)
        return panel
    }
    private fun LinearLayout.slider(name: String, initial: Float, change: (Float) -> Unit) {
        val text = label("",13,muted)
        put(text)
        put(SeekBar(this@MainActivity).apply {
            max = 100
            progress = (initial*100).roundToInt()
            text.text = "$name    $progress%"
            minimumHeight = dp(40)
            contentDescription = name
            setOnSeekBarChangeListener(object : SeekBar.OnSeekBarChangeListener {
                override fun onProgressChanged(bar: SeekBar, v: Int, user: Boolean) {
                    text.text = "$name    $v%"
                    if (user) change(v/100f)
                }
                override fun onStartTrackingTouch(bar: SeekBar) {}
                override fun onStopTrackingTouch(bar: SeekBar) {}
            })
        })
    }
    private val prefs by lazy { getSharedPreferences("studio",0) }
    private val media by lazy { NowPlaying(this){ if(::deck.isInitialized) refresh() } }
    private lateinit var deck:StudioView
    private lateinit var meters:Meters
    private lateinit var compact:StudioView
    private lateinit var ampLabel:TextView
    private lateinit var amp:StudioView
    private lateinit var room:StudioView
    private lateinit var trackName:TextView
    private lateinit var artist:TextView
    private lateinit var fileButton:Button
    private lateinit var cover:ImageView
    private lateinit var transport:Button
    private lateinit var pages:FrameLayout
    private lateinit var root:FrameLayout
    private lateinit var eqPage:LinearLayout
    private lateinit var ampPage:LinearLayout
    private lateinit var nav:LinearLayout
    private var tab=0
    private var band=0
    private var skin=0
    private var pressing=0
    private var focusSource=0
    private var rememberedAmp=1
    private var inRoom=false
    private var lastArt:Bitmap?=null
    private val discKeys="Black Oxblood Amber Jade Cobalt Pearl Orchid Lagoon Glitter Splatter Marble Eclipse Split Picture Smoke Bone Clear".split(" ")
    private val skins="Studio Graphite Porcelain Chrome Walnut".split(" ")
    private val names=listOf("300B SET","KT88 Push-Pull","EL84 Chime","6L6 Reserve","6V6 Velvet")
    private fun t(k:String)=Words[k]
    private fun choose(title:String, items:List<String>, current:Int, select:(Int)->Unit) {
        android.app.AlertDialog.Builder(this).setTitle(title).setSingleChoiceItems(items.toTypedArray(),current){ dialog,i ->
            dialog.dismiss()
            select(i)
        }.show()
    }
    private fun style(){
        for(v in listOf(deck,amp,room,compact)){
            v.skin=skin
            v.disc=pressing
            v.model=Lab.settings.tube.takeIf { it!=0 } ?: rememberedAmp
            v.invalidate()
        }
        prefs.edit().putInt("skin",skin).putInt("disc",pressing).putInt("amp",rememberedAmp).apply()
    }
    private fun LinearLayout.row(vararg items:View){
        put(LinearLayout(this@MainActivity).apply {
            items.forEachIndexed { i,v -> put(v,1f,if(i>0) 4 else 0) }
        })
    }
    private fun LinearLayout.check(name:String,on:Boolean,change:(Boolean)->Unit)=CheckBox(this@MainActivity).apply {
        text=name
        isChecked=on
        textSize=14f
        setOnCheckedChangeListener { _,value -> change(value) }
    }
    private fun LinearLayout.knob(title:String,maxValue:Int,value:Int,format:(Int)->String,change:(Int)->Unit){
        val desc=label(title+"    "+format(value),14,pale)
        put(desc)
        put(SeekBar(this@MainActivity).apply {
            max=maxValue
            progress=value
            minimumHeight=dp(40)
            contentDescription=title
            setOnSeekBarChangeListener(object:SeekBar.OnSeekBarChangeListener{
                override fun onStartTrackingTouch(v:SeekBar){}
                override fun onStopTrackingTouch(v:SeekBar){ saveSettings(prefs,Lab.settings) }
                override fun onProgressChanged(v:SeekBar,i:Int,user:Boolean){
                    if(user){ desc.text=title+"    "+format(i); change(i) }
                }
            })
        })
    }
    private fun equalizer(){
        eqPage.removeAllViews()
        val s=Lab.settings
        val b=s.bands[band]
        val presets=listOf("eqFlat","eqBass","eqVocals","eqWarm","eqAir","eqRock").map(::t)
        val index=Equalization.presets.indexOf(s.bands)
        val plot=CurveView(this).apply { selected=band }
        val preset=button((presets.getOrNull(index) ?: t("eqCustom"))+"  ▾"){
            choose(t("eqPreset"),presets,Equalization.presets.indexOf(Lab.settings.bands)){
                Lab.settings=Lab.settings.copy(eq=true,bands=Equalization.presets[it])
                equalizer()
            }
        }
        fun edit(value:Band){
            val list=Lab.settings.bands.toMutableList()
            list[band]=value
            Lab.settings=Lab.settings.copy(bands=list)
            plot.bands=list
            preset.text=t("eqCustom")+"  ▾"
        }
        with(eqPage){
            put(label(t("eqParametric"),19))
            row(preset,PowerSwitch("equalizer",s.eq){Lab.settings=Lab.settings.copy(eq=it); equalizer()})
            addView(plot,LinearLayout.LayoutParams(-1,dp(143)))
            row(*(0..4).map { i->button("0"+(i+1)){band=i; equalizer()}.apply {
                if(i==band) {background=bg(amber);setTextColor(Color.BLACK)}
            }}.toTypedArray())
            val filters=listOf("eqBell","eqLowShelf","eqHighShelf").map(::t)
            row(check(t("eqBandEnabled"),b.enabled){edit(Lab.settings.bands[band].copy(enabled=it))},
                button(filters[b.kind]+"  ▾"){
                    choose(t("eqShape"),filters,b.kind){edit(Lab.settings.bands[band].copy(kind=it)); equalizer()}
                })
            fun frequency(i:Int)=(20*1000.0.pow(i/1000.0)).roundToInt()
            knob(t("eqFrequency"),1000,(log10(b.hz/20.0)*1000/3).roundToInt(),{ "${frequency(it)} Hz" }){
                edit(Lab.settings.bands[band].copy(hz=frequency(it)))
            }
            knob(t("eqGain"),240,(b.gain*10).roundToInt()+120,{"${(it-120)/10f} dB"}){
                edit(Lab.settings.bands[band].copy(gain=(it-120)/10f))
            }
            knob("Q",775,(b.q*100).roundToInt()-25,{"${(it+25)/100f}"}){
                edit(Lab.settings.bands[band].copy(q=(it+25)/100f))
            }
            put(label(t("eqWidthHint"),13,muted))
        }
    }
    private fun amplifier(){
        ampPage.removeAllViews()
        val s=Lab.settings
        val model=rememberedAmp-1
        with(ampPage){
            put(label(t("ampTitle"),20))
            amp=StudioView(this@MainActivity).apply {ampOnly=true}
            put(amp)
            row(button(names[model]+"  ▾"){
                choose(t("ampTitle"),names,model){
                    rememberedAmp=it+1
                    Lab.settings=Lab.settings.copy(tube=rememberedAmp)
                    amplifier()
                }
            },PowerSwitch("ampTitle",s.tube>0){
                Lab.settings=Lab.settings.copy(tube=if(it) rememberedAmp else 0)
                amplifier()
            })
            put(label(t(listOf("amp300BDetail","ampKT88Detail","ampEL84Detail","amp6L6Detail","amp6V6Detail")[model]),14,muted))
            slider(t("ampDrive"),s.drive){Lab.settings=Lab.settings.copy(drive=it)}
            put(label(t("info"),13,muted))
        }
        style()
    }
    private fun processingOn()=when {
        Lab.demo -> !Lab.settings.bypass
        else -> liveMode
    }
    private fun togglePower(){
        when {
            Lab.demo -> Lab.settings=Lab.settings.copy(bypass=!Lab.settings.bypass)
            effect!=null || sessions.isNotEmpty() -> toggleEffect(true)
            else -> android.widget.Toast.makeText(this,t("waiting"),android.widget.Toast.LENGTH_SHORT).show()
        }
        refresh()
    }
    private fun showTab(i:Int){
        tab=i
        for(j in 0..3){
            pages.getChildAt(j).visibility=if(i==j) View.VISIBLE else View.GONE
            (nav.getChildAt(j) as Button).apply {
                setTextColor(if(i==j) Color.BLACK else muted)
                background=bg(if(i==j) amber else Color.TRANSPARENT)
            }
        }
        if(i==1) equalizer()
        if(i==2) amplifier()
        refresh()
    }
    private var playlist:android.net.Uri?=null

    override fun onSaveInstanceState(out:Bundle){
        super.onSaveInstanceState(out)
        out.putString("playlist",playlist?.toString())
    }

    private fun openMusic() {
        choose(t("openMusic"),listOf(t("filesChoice"),t("folderChoice"),t("playlistChoice")),-1){ choice ->
            when(choice){
                0 -> startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("audio/*")
                    .putExtra(Intent.EXTRA_ALLOW_MULTIPLE,true).addCategory(Intent.CATEGORY_OPENABLE),13)
                1 -> startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE),14)
                2 -> startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).setType("*/*")
                    .addCategory(Intent.CATEGORY_OPENABLE),15)
            }
        }
    }

    private fun showQueue(){
        val songs=LocalAudio.queue
        if(songs.isEmpty()) return
        choose(t("playQueue"),songs.map { it.name },LocalAudio.position){ index ->
            if(songs===LocalAudio.queue) LocalAudio.select(index)
        }
    }
    private fun mediaAccess(){
        android.app.AlertDialog.Builder(this).setMessage(t("access")).setNegativeButton(t("cancel"),null)
                    .setPositiveButton(t("settings")){_,_->runCatching {
                        startActivity(Intent(android.provider.Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                    }}.show()
    }
    private fun grooveMenu(){
        val g=Lab.groove
        val speeds=listOf("33⅓","45","78")
        val pickup=listOf("—","MM","MC")
        fun update(value:GrooveSetup) {
            Lab.groove=value
            val song=LocalAudio.queue.firstOrNull()
            if(song!=null && song.album.isNotEmpty()){
                val custom=getSharedPreferences(song.album,0)
                custom.edit().putFloat("wear."+song.surface,value.wear).putInt("pickup",value.pickup).apply()
            } else value.save(prefs)
            grooveMenu()
        }
        choose(t("vinyl"),listOf("RPM · "+speeds[g.rpm],t("pickup")+" · "+pickup[g.pickup],
            t("wear")+" · "+(100*g.wear).roundToInt()+"%",t("clean")),-1){ index->
            when(index){
                0->choose("RPM",speeds,g.rpm){update(g.copy(rpm=it))}
                1->choose(t("pickup"),pickup,g.pickup){update(g.copy(pickup=it))}
                3->cleanRecord()
                2->choose(t("wear"),List(11){"${it*10}%"},(10*g.wear).roundToInt()){update(g.copy(wear=it/10f))}
            }
        }
    }
    private fun cleanRecord(){
        val song=LocalAudio.queue.firstOrNull()
        android.animation.ValueAnimator.ofFloat(0f,1f).apply{
            duration=1500
            addUpdateListener {
                Surface.brush=it.animatedValue as Float
                deck.invalidate();compact.invalidate()
            }
            addListener(object:android.animation.AnimatorListenerAdapter(){
                override fun onAnimationEnd(animation:android.animation.Animator){
                    Surface.brush=-1f
                    if(song==LocalAudio.queue.firstOrNull()){
                        Lab.groove=Lab.groove.copy(wear=0f)
                        if(song!=null && song.album.isNotEmpty())
                            getSharedPreferences(song.album,0).edit().putFloat("wear."+song.surface,0f).apply()
                        else Lab.groove.save(prefs)
                    }
                    deck.invalidate();compact.invalidate()
                }
            })
            start()
        }
    }
    private var readingShelf=false
    private fun shelf(){
        if(readingShelf)return
        readingShelf=true
        Thread({
            val entries=Records.list(applicationContext).map { ShelfEntry.read(applicationContext,it) }
            main.post {
                readingShelf=false
                if(!isFinishing && !isDestroyed)showShelf(entries)
            }
        },"VinylShelf").start()
    }

    private fun arrangeShelf(entries:List<ShelfEntry>){
        val groups=listOf("shelfNone","shelfArtist","shelfYear","shelfDecade","shelfType")
        val sorts=listOf("shelfAlbum","shelfArtist","shelfYear","shelfType","shelfPlays","shelfWear")
        val box=LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL
            val pad=(20*resources.displayMetrics.density).toInt()
            setPadding(pad,pad,pad,0)
        }
        fun field(name:String,keys:List<String>):Spinner{
            val spinner=Spinner(this).apply{
                id=View.generateViewId()
                adapter=ArrayAdapter(this@MainActivity,android.R.layout.simple_spinner_dropdown_item,keys.map{t(it)})
                setSelection(keys.indexOf(prefs.getString(name,keys.first())).coerceAtLeast(0))
            }
            box.addView(TextView(this).apply{text=t(name);labelFor=spinner.id})
            box.addView(spinner)
            return spinner
        }
        val group=field("shelfGroup",groups)
        val sort=field("shelfSort",sorts)
        val reverse=CheckBox(this).apply{text=t("shelfReverse");isChecked=prefs.getBoolean("shelfReverse",false)}
        box.addView(reverse)
        android.app.AlertDialog.Builder(this).setTitle(t("shelfArrange")).setView(ScrollView(this).apply{addView(box)})
            .setNegativeButton(t("cancel"),null).setPositiveButton("OK"){_,_->
                prefs.edit().putString("shelfGroup",groups[group.selectedItemPosition])
                    .putString("shelfSort",sorts[sort.selectedItemPosition]).putBoolean("shelfReverse",reverse.isChecked).apply()
            }.setOnDismissListener{if(!isDestroyed && !isFinishing)showShelf(entries)}.show()
    }

    private fun showShelf(entries:List<ShelfEntry>, folder:Pair<String,List<ShelfEntry>>?=null){
        val group=prefs.getString("shelfGroup",null) ?: "shelfNone"
        val order=prefs.getString("shelfSort",null) ?: "shelfAlbum"
        val reverse=prefs.getBoolean("shelfReverse",false)
        val queue=LocalAudio.queue
        val action=if(queue.isEmpty()) t("openMusic") else t("addRecord")
        val folders=if(folder==null)ShelfEntry.folders(entries,group) else emptyList()
        val albums=if(folders.isEmpty())(folder?.second ?: entries).sortedWith(ShelfEntry.comparator(order,reverse)) else emptyList()
        val rows=mutableListOf<String>()
        if(folder==null)rows.addAll(listOf(action,t("importShelf")))
        val offset=rows.size
        for((name,items) in folders)rows.add(name.ifBlank{t("shelfUnknown")}+"   ·   "+items.size)
        for(entry in albums)rows.add(ShelfEntry.caption(entry,::t))
        val adapter=object:ArrayAdapter<String>(this,android.R.layout.simple_list_item_1,rows){
            override fun getView(position:Int,reuse:View?,parent:ViewGroup):View{
                val label=super.getView(position,reuse,parent) as TextView
                label.isSingleLine=false
                label.setPadding(30,20,30,20)
                label.compoundDrawablePadding=20
                val index=position-offset
                val isFolder=index in folders.indices
                label.setTypeface(null,if(isFolder) android.graphics.Typeface.BOLD else android.graphics.Typeface.NORMAL)
                label.textSize=16f
                val cover=albums.getOrNull(index)?.let{java.io.File(it.record.dir,"cover")}
                val drawable=if(isFolder)getDrawable(R.drawable.shelf_folder) else if(cover?.isFile==true){
                    val opts=BitmapFactory.Options().apply{inJustDecodeBounds=true}
                    BitmapFactory.decodeFile(cover.path,opts)
                    while(max(opts.outHeight,opts.outWidth)/opts.inSampleSize>256)opts.inSampleSize*=2
                    opts.inJustDecodeBounds=false
                    BitmapFactory.decodeFile(cover.path,opts)?.let{android.graphics.drawable.BitmapDrawable(resources,it)}
                }else null
                val edge=((if(isFolder)32 else 52)*resources.displayMetrics.density).toInt()
                drawable?.setBounds(0,0,edge,edge)
                label.setCompoundDrawables(drawable,null,null,null)
                return label
            }
        }
        val dialog=android.app.AlertDialog.Builder(this)
            .setTitle(folder?.first?.ifBlank{t("shelfUnknown")} ?: t("shelf"))
        if(folder==null)dialog.setNeutralButton(t("shelfArrange")){_,_->arrangeShelf(entries)}
        else {
            dialog.setNegativeButton("‹  "+t("shelf")){_,_->showShelf(entries)}
            dialog.setOnCancelListener { if(!isFinishing && !isDestroyed)showShelf(entries) }
        }
        dialog.setAdapter(adapter){_,i->
            val index=i-offset
            if(index in folders.indices){
                showShelf(entries,folders[index])
                return@setAdapter
            }
            if(folder==null && i==1){
                startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE),17)
                return@setAdapter
            }
            if(folder==null && i==0){
                if(queue.isEmpty()){openMusic();return@setAdapter}
                val field=EditText(this).apply{setText(queue.first().name.substringBeforeLast('.'))}
                android.app.AlertDialog.Builder(this).setTitle(action).setView(field)
                  .setNegativeButton(t("cancel"),null).setPositiveButton("OK"){_,_->
                    val title=field.text.toString().trim().ifEmpty{queue.first().name}
                    val context=applicationContext
                    val color=pressing
                    Toast.makeText(this,t("loadingSongs"),Toast.LENGTH_SHORT).show()
                    Thread({
                        val result=runCatching{Records.save(context,queue,title,color)}
                        main.post{if(!isDestroyed && !isFinishing){
                           if(result.isSuccess)shelf() else Toast.makeText(this,t("emptySongs"),Toast.LENGTH_LONG).show()
                        }}
                    },"VinylImport").start()
                  }.show()
            } else {
                val r=albums.getOrNull(index)?.record ?: return@setAdapter
                val indices=r.cut.sides.indices.filter{r.cut.sides[it].isNotEmpty()}
                val sides=indices.map{(it/2+1).toString()+" · "+('A'+it)+" · "+r.tracks[r.cut.sides[it].first()].name}
                choose(r.title,sides+t("history")+t("edTitle")+t("deleteRecord"),-1){ n->
                    if(n==sides.size){
                        val history=getSharedPreferences(r.dir.name,0).getString("history","—")
                        android.app.AlertDialog.Builder(this).setTitle(r.title).setMessage(history).setPositiveButton("OK",null).show()
                    } else if(n==sides.size+1){
                        if(LocalAudio.queue.any{it.album==r.dir.name})Toast.makeText(this,t("stopFirst"),Toast.LENGTH_SHORT).show()
                        else EditionDialog(this,r){shelf()}.show()
                    } else if(n>sides.size){
                        if(LocalAudio.queue.any{it.stamp==r.stamp})Toast.makeText(this,t("stopFirst"),Toast.LENGTH_SHORT).show()
                        else android.app.AlertDialog.Builder(this).setTitle(t("deleteRecord")).setMessage(r.title)
                          .setNegativeButton(t("cancel"),null).setPositiveButton("OK"){_,_->
                            if(r.dir.deleteRecursively()){ if(mounted?.dir==r.dir)eject();deleteSharedPreferences(r.dir.name) }
                            shelf()
                          }.show()
                    } else {
                        mount(r,indices[n])
                    }
                }
            }
        }.show()
    }
    private fun menu(){
        val entries=listOf(t("appearance"),t("disc"),t("languageMenu"),t("media"),t("shelf"),"RPM · MM / MC",t("help"))
        choose("Vinyl Tone",entries,-1){ option->
            when(option){
                0->choose(entries[0],skins.map { t("skin"+it) },skin){skin=it;rebuild()}
                1->choose(entries[1],discKeys.map { t("disc"+it) },pressing){pressing=it;style()}
                2->choose(entries[2],Words.languages,Words.lang){
                    Words.lang=it
                    prefs.edit().putInt("lang",it).apply()
                    val widgets=android.appwidget.AppWidgetManager.getInstance(this)
                    ShelfWidget().onUpdate(this,widgets,widgets.getAppWidgetIds(ComponentName(this,ShelfWidget::class.java)))
                    val text=response.text
                    layout()
                    response.text=text
                    updateSession()
                }
                3->mediaAccess()
                4->shelf()
                5->grooveMenu()
                else->android.app.AlertDialog.Builder(this).setTitle(t("help"))
                    .setMessage("Vinyl Tone v${BuildConfig.VERSION_NAME}\n\n" + listOf("localGuide","guide","info","access").joinToString("\n\n"){t(it)})
                    .setPositiveButton("OK",null).show()
            }
        }
    }
    private fun immersive(enabled:Boolean){
        inRoom=enabled
        root.getChildAt(0).visibility=if(enabled) View.GONE else View.VISIBLE
        root.getChildAt(1).visibility=if(enabled) View.VISIBLE else View.GONE
        @Suppress("DEPRECATION")
        window.decorView.systemUiVisibility=if(enabled) 5894 else 0
        refresh()
    }
    private fun leaveDetail():Boolean {
        if(inRoom) immersive(false) else if(tab!=0)showTab(0) else return false
        return true
    }
    override fun onKeyUp(code:Int,event:KeyEvent):Boolean {
        if(code==KeyEvent.KEYCODE_BACK && !event.isCanceled && leaveDetail()) return true
        return super.onKeyUp(code,event)
    }
    private fun layout(){
        root=FrameLayout(this)
        val wrapper=LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL
            setPadding(dp(14),dp(5),dp(14),dp(8))
            setOnApplyWindowInsetsListener { v,ins ->
                @Suppress("DEPRECATION")
                v.setPadding(dp(14)+ins.systemWindowInsetLeft,ins.systemWindowInsetTop+dp(6),
                    dp(14)+ins.systemWindowInsetRight,dp(8)+ins.systemWindowInsetBottom)
                ins
            }
        }
        root.addView(wrapper)
        val head=LinearLayout(this)
        with(head){
            addView(label("Vinyl Tone",if(wide)23 else 29).apply {typeface=Typeface.SERIF},
                LinearLayout.LayoutParams(if(wide)dp(147) else 0,-2,if(wide)0f else 1f))
            addView(button("3D"){immersive(true)},dp(56),dp(46))
            addView(button("•••"){menu()}.apply { contentDescription=t("appearance") },dp(56),dp(46))
        }
        wrapper.put(head)
        nav=LinearLayout(this)
        listOf(t("vinyl"),"EQ",t("amp"),t("tools")).forEachIndexed { i,title ->
            nav.put(button(title){showTab(i)}.apply {setPadding(0,0,0,0)},1f)
        }
        if(wide) head.addView(nav,1,LinearLayout.LayoutParams(0,-2,1f).apply {marginEnd=dp(14)})
        else wrapper.put(nav)
        pages=FrameLayout(this)
        wrapper.addView(pages,LinearLayout.LayoutParams(-1,0,1f))
        val sections=List(4){
            val page=LinearLayout(this).apply {
                orientation=LinearLayout.VERTICAL
                setPadding(dp(2),dp(10),dp(2),dp(8))
            }
            pages.addView(ScrollView(this).apply { addView(page); isVerticalScrollBarEnabled=false })
            page
        }
        val scene=FrameLayout(this)
        room=StudioView(this).apply {room=true;empty=prefs.getBoolean("emptyDeck",false)}
        scene.addView(room)
        scene.addView(button("×"){immersive(false)}.apply {textSize=23f},FrameLayout.LayoutParams(dp(52),dp(52),Gravity.END or Gravity.BOTTOM).apply {setMargins(0,0,dp(18),dp(32))})
        root.addView(scene)
        scene.visibility=View.GONE
        eqPage=sections[1]
        ampPage=sections[2]
        body=sections[0]
        deck=StudioView(this).apply {
            contentDescription=t("disc")
            empty=prefs.getBoolean("emptyDeck",false)
            onEject={eject()}
            hasRecord=mounted!=null
            onDisc={pressing=(pressing+1)%17;style()}
            onArm={if(it!=active) togglePower()}
        }
        val deckPage=body
        if(wide){
            val line=LinearLayout(this).apply {gravity=Gravity.CENTER_VERTICAL}
            pages.removeViewAt(0)
            line.addView(deck,LinearLayout.LayoutParams(0,-2,.92f))
            (deckPage.parent as ViewGroup).removeView(deckPage)
            line.addView(ScrollView(this).apply {addView(deckPage)},
                LinearLayout.LayoutParams(0,-1,1f).apply{marginStart=dp(14)})
            pages.addView(line,0)
        } else body.put(deck)
        val player=LinearLayout(this).apply { gravity=Gravity.CENTER_VERTICAL; setPadding(0,dp(8),0,dp(4)) }
        cover=ImageView(this).apply {
            scaleType=ImageView.ScaleType.CENTER_CROP
            contentDescription=t("media")
            setOnClickListener { if(LocalAudio.playing) showQueue() else mediaAccess() }
        }
        player.addView(cover,dp(48),dp(48))
        trackName=label("",15).apply {setSingleLine();ellipsize=android.text.TextUtils.TruncateAt.END}
        artist=label("",12,muted).apply {setSingleLine();ellipsize=android.text.TextUtils.TruncateAt.END}
        player.put(LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL
            put(trackName);put(artist)
            setOnClickListener { if(LocalAudio.playing) showQueue() else if(!media.granted && !Lab.demo) mediaAccess() }
        },1f,9)
        for(i in -1..1){
            val b=button(listOf("Ι◀","▶","▶Ι")[i+1]){
                if(LocalAudio.playing) {
                    if(i==0) LocalAudio.paused=!LocalAudio.paused
                    else if(LocalAudio.position+i in LocalAudio.queue.indices) LocalAudio.move(i)
                    else adjacent(i)?.let { mount(mounted!!,it) }
                }
                else if(!Lab.demo && mounted!=null) mount(mounted!!,if(i==0) mountedSide else adjacent(i) ?: mountedSide)
                else if(!Lab.demo) media.command(i)
            }.apply {
                contentDescription=t(listOf("previousTrack","playPause","nextTrack")[i+1])
                setPadding(0,0,0,0)
                textSize=17f
            }
            if(i==0) transport=b
            player.addView(b,dp(44),dp(48))
        }
        body.put(player)
        val shortcuts=LinearLayout(this)
        shortcuts.put(button(t("shelf")){shelf()},1f)
        val studio=prefs.getBoolean("showStudio",false)
        shortcuts.put(button(t(if(studio)"listenPage" else "studioPage")){
            prefs.edit().putBoolean("showStudio",!studio).apply()
            rebuild()
        },1f)
        body.put(shortcuts)
        val profiles=listOf("hiFi","warm","vintage").map(::t)
        val profileBar=LinearLayout(this)
        fun profile(i:Int){
            Lab.settings=Lab.settings.copy(profile=i)
            for(j in 0..2) (profileBar.getChildAt(j) as Button).apply {
                setTextColor(if(j==i) amber else muted)
                background=bg(if(j==i) 0xff38312c.toInt() else Color.TRANSPARENT)
            }
        }
        profiles.forEachIndexed { i,name -> profileBar.put(button(name){profile(i)},1f) }
        body.put(profileBar)
        profile(Lab.settings.profile)
        val knobs=LinearLayout(this).apply{orientation=LinearLayout.HORIZONTAL}
        fun addKnob(title:String,value:Float,action:(Float)->Unit){
            knobs.put(LinearLayout(this).apply {
                orientation=LinearLayout.VERTICAL
                slider(title,value,action)
            },1f)
        }
        addKnob(t("coloration"),Lab.settings.amount){Lab.settings=Lab.settings.copy(amount=it)}
        addKnob(t("recordNoise"),Lab.settings.noise){SurfaceService.muted=false; Lab.settings=Lab.settings.copy(noise=it)}
        body.put(knobs)
        if(!studio){knobs.visibility=View.GONE;profileBar.visibility=View.GONE}
        fileButton=button(t("openMusic")){
            if(PlaybackService.loading) {
                startService(Intent(this,PlaybackService::class.java).setAction("stop"))
            } else if(Lab.demo) Lab.stopDemo=true
            else openMusic()
        }
        val rack=LinearLayout(this).apply {
            orientation=LinearLayout.VERTICAL
            setPadding(0,dp(10),0,dp(12))
        }
        compact=StudioView(this).apply {
            ampOnly=true
            contentDescription=t("ampTitle")
        }
        ampLabel=label("",13,amber).apply {
            gravity=Gravity.CENTER
            letterSpacing=.09f
        }
        rack.put(ampLabel)
        rack.put(compact)
        rack.setOnClickListener { showTab(2) }
        if(studio && !wide && resources.configuration.screenHeightDp>705) body.put(rack)
        body.put(fileButton)
        body=sections[3]
        with(panel(t("meterTitle")+"   /   dBFS")){
            status=label("",14)
            input=label("",13).apply {typeface=Typeface.MONOSPACE}
            output=label("",13).apply {typeface=Typeface.MONOSPACE}
            put(status);put(input)
            meters=Meters(this@MainActivity)
            addView(meters,LinearLayout.LayoutParams(-1,dp(42)))
            put(output)
            demo=button(t("demo")){
                if(Lab.demo) Lab.stopDemo=true else Lab.startDemo()
                refresh()
            }
            put(demo)
            put(label(t("meterHelp"),12,muted))
        }
        with(panel(t("source"))){
            session=label("")
            put(session)
            put(button(t("source")+"  ▾"){
                if(effect==null && sessions.isNotEmpty()){
                    val ids=sessions.keys.toList()
                    choose(t("source"),ids.map { "${sessions[it]} · #$it" },ids.indexOf(selectedId())){
                        focusSource=ids[it]
                        updateSession()
                    }
                }
            })
            response=label("",13,amber)
            put(response)
            apply=button(""){toggleEffect()}
            put(apply)
            put(label(t("info"),13,muted))
        }
        live=PowerSwitch("processing",false) { on ->
            if (on != processingOn()) togglePower()
        }
        if(wide){
            val bottom=LinearLayout(this)
            (fileButton.parent as ViewGroup).removeView(fileButton)
            bottom.put(fileButton,1f)
            bottom.put(live,1f,12)
            wrapper.put(bottom)
        } else wrapper.put(live)
        amplifier()
        equalizer()
        setContentView(root)
        updateSession()
        showTab(tab)
    }

    private var mounted:Record?=null
    private var mountedSide=0
    private var sleeve:android.graphics.Bitmap?=null
    private var mountRevision=0
    private fun place(r:Record,side:Int){
        mounted=r
        mountedSide=side
        val custom=getSharedPreferences(r.dir.name,0)
        pressing=custom.getInt("disc",0)
        Surface.size=r.cut.size
        Lab.groove=GrooveSetup.load(custom).copy(rpm=r.cut.rpm,wear=custom.getFloat("wear."+(side/2),custom.getFloat("wear",0f)))
        Lab.settings=loadSettings(custom)
        sleeve=android.graphics.BitmapFactory.decodeFile(java.io.File(r.dir,"cover").path)
        prefs.edit().putString("mounted",r.dir.name).putInt("mountedSide",side).putBoolean("emptyDeck",false).apply()
    }
    private fun adjacent(delta:Int):Int? {
        val r=mounted ?: return null
        var n=mountedSide+delta
        while(n in r.cut.sides.indices){
            if(r.cut.sides[n].isNotEmpty())return n
            n+=delta
        }
        return null
    }
    private fun eject(){
        if(mounted==null || PlaybackService.loading)return
        mountRevision++
        if(LocalAudio.playing) Lab.stopDemo=true
        mounted=null
        sleeve=null
        prefs.edit().remove("mounted").putBoolean("emptyDeck",true).apply()
        deck.exchange(false,true)
        room.empty=true;room.invalidate()
    }
    private fun mount(r:Record,side:Int){
        if(PlaybackService.loading || (Lab.demo && !LocalAudio.playing)){
            Toast.makeText(this,t("stopFirst"),Toast.LENGTH_SHORT).show()
            return
        }
        val change=mounted?.dir!=r.dir || mountedSide!=side
        val flip=mounted?.dir==r.dir && mountedSide/2==side/2
        val token=++mountRevision
        if(LocalAudio.playing) Lab.stopDemo=true
        fun start(){
            if(token!=mountRevision || isDestroyed)return
            if(Lab.demo){ main.postDelayed({start()},60); return }
            place(r,side)
            rebuild()
            if(change)deck.exchange(flip,false)
            startForegroundService(Intent(this,PlaybackService::class.java).setData(android.net.Uri.parse("vinyl-record:"+r.dir.name))
                .putExtra("record",r.dir.name).putExtra("side",side))
        }
        start()
    }
    private fun rebuild(){
        val text=response.text
        val open=inRoom
        layout()
        response.text=text
        if(open) immersive(true)
    }
    override fun onConfigurationChanged(config:android.content.res.Configuration){
        super.onConfigurationChanged(config)
        rebuild()
    }
    override fun onNewIntent(intent:Intent) {
        super.onNewIntent(intent)
        if(intent.action=="app.vinyltone.SHELF") shelf()
    }
    override fun onCreate(savedInstanceState:Bundle?){
        super.onCreate(savedInstanceState)
        playlist=savedInstanceState?.getString("playlist")?.let { android.net.Uri.parse(it) }
        if(Build.VERSION.SDK_INT>=33) {
            onBackInvokedDispatcher.registerOnBackInvokedCallback(0) {
                if(!leaveDetail()) finish()
            }
        }
        Lab.groove=GrooveSetup.load(prefs)
        Words.lang=prefs.getInt("lang",0)
        if(!LocalAudio.playing) Lab.settings=loadSettings(prefs)
        skin=prefs.getInt("skin",0)
        pressing=prefs.getInt("disc",0)
        rememberedAmp=prefs.getInt("amp",1)
        prefs.getString("mounted",null)?.let { id ->
            val side=prefs.getInt("mountedSide",0)
            Records.list(this).firstOrNull{it.dir.name==id && !it.cut.sides.getOrNull(side).isNullOrEmpty()}?.let{place(it,side)}
        }
        layout()
        if(intent.action=="app.vinyltone.SHELF") main.post { shelf() }
        val filter = IntentFilter(AudioEffect.ACTION_OPEN_AUDIO_EFFECT_CONTROL_SESSION)
        filter.addAction(AudioEffect.ACTION_CLOSE_AUDIO_EFFECT_CONTROL_SESSION)
        val flags = if (Build.VERSION.SDK_INT >= 33) RECEIVER_EXPORTED else 0
        registerReceiver(receiver,filter,flags)
        updateSession()
    }

    private val tick = object : Runnable {
        override fun run() { refresh(); main.postDelayed(this,if(Lab.demo) 100 else if(liveMode) 170 else 500) }
    }
    private fun refresh() {
        refreshCurve()
        val reading = Lab.reading
        fun db(a: Float) = if (a <= 0f) "   −∞" else if (a < .001f) "  <−60" else String.format(Locale.US,"%5.1f",20*log10(a))
        fun row(name: String, i: Int): String {
            if (reading == null) return "$name   L    —    R    —"
            val clip = if (max(reading.peak[i],reading.peak[i+1]) > 1) "  CLIP" else ""
            return "$name   L ${db(reading.rms[i])}   R ${db(reading.rms[i+1])}$clip"
        }
        val local=Lab.demo
        val file=LocalAudio.playing
        val noiseWanted = liveMode && applied && !local &&
            !Lab.settings.bypass && Lab.settings.noise > 0f
        val token = if (noiseWanted) media.tokenFor(sessions[activeId]) else null
        if (visible) surface(if (SurfaceService.muted) null else token)
        val active=if(local) !Lab.settings.bypass && !LocalAudio.paused else applied && (!media.granted || media.playing || !media.connected)
        if((file && LocalAudio.queue.firstOrNull()?.album=="") || (local && !file && !Lab.stopDemo && !PlaybackService.loading)){
            if(mounted!=null || deck.empty){
                mounted=null; sleeve=null; deck.empty=false; room.empty=false; deck.hasRecord=false; deck.invalidate()
                prefs.edit().remove("mounted").putBoolean("emptyDeck",false).apply()
            }
        }
        val art=if(file) LocalAudio.cover ?: sleeve else sleeve
        if(art!==lastArt || cover.drawable==null) {
            lastArt=art
            if(art==null) cover.setImageResource(R.drawable.record) else cover.setImageBitmap(art)
        }
        for(view in listOf(deck,room,amp,compact)){
            view.ampEnabled=Lab.settings.tube>0
            val on=active && (!view.ampOnly || Lab.settings.tube>0)
            if(view.active!=on || view.art!==art) {
                view.active=on
                view.art=art
                view.invalidate()
            }
        }
        val src=sessions[selectedId()]
        fun TextView.show(value:String){ if(text.toString()!=value) text=value }
        ampLabel.show(names[rememberedAmp-1].uppercase(Locale.ROOT)+"   ·   "+
            if(Lab.settings.tube==0)t("disable") else "${(Lab.settings.drive*100).roundToInt()}%")
        trackName.show(when { file->LocalAudio.title;local->t("demo");mounted!=null->mounted!!.title;else->src ?: t("nowPlaying") })
        val total=LocalAudio.queue.size
        val index=LocalAudio.position
        cover.contentDescription=t(if(file) "playQueue" else "media")
        artist.show(if(file && total>1) t("playQueue")+" · ${index+1} / $total" else if(local) Lab.status else if(mounted!=null) mounted!!.title+" · "+('A'+mountedSide) else if(!media.granted) t("artHint") else if(src==null) t("waiting") else t(if(applied)"processingOn" else "processingOff"))
        transport.show(if(if(local) !LocalAudio.paused else mounted==null && media.playing) "Ⅱ" else "▶")
        val controls=transport.parent as LinearLayout
        for(i in 2..4 step 2) controls.getChildAt(i).apply {
            val another=adjacent(i-3)!=null
            visibility=if(local && total<2 && !another) View.GONE else View.VISIBLE
            isEnabled=another || (!local && mounted==null) || (file && index+i-3 in LocalAudio.queue.indices)
        }
        transport.isEnabled=!local || file
        live.update(processingOn(),local ||
            (src!=null && (effect==null || liveMode)))
        val surfaceState = when {
            !noiseWanted -> ""
            SurfaceService.failed -> t("error")
            SurfaceService.muted -> t("noiseStopped")
            !media.granted -> t("noiseAccess")
            token == null -> t("noiseWaiting")
            SurfaceService.audible -> t("recordNoise")
            else -> ""
        }
        val meterState = if(applied && !local) effectLabel()
            else t(Lab.status)+(reading?.route?.let { " · "+t(it) } ?: "")
        status.show(if(surfaceState.isEmpty()) meterState else "$meterState · $surfaceState")
        if(reading!=null || !input.text.contains("—")){
            meters.invalidate()
            input.show(row(t("meterInput"),0))
            output.show(row(t("meterOutput"),2))
        }
        fileButton.show(if(PlaybackService.loading) t("loadingSongs")+" · "+t("stop")
            else t(if(local)"stop" else "openMusic"))
        demo.show(t(if(local)"stop" else "demo"))
        demo.isEnabled=!PlaybackService.loading
    }
    @Deprecated("Legacy document picker result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode,resultCode,data)
        if(requestCode==17 && resultCode==RESULT_OK){
            val uri=data?.data ?: return
            val color=pressing
            Toast.makeText(this,t("loadingSongs"),Toast.LENGTH_SHORT).show()
            Thread{
                val result=runCatching{
                    val songs=Library.load(applicationContext,Intent().setData(uri).putExtra("folder",true)).songs
                    Discography.import(applicationContext,songs,color)
                }
                main.post{
                    if(!isDestroyed && !isFinishing){
                        if(result.isSuccess)shelf() else Toast.makeText(this,t("emptySongs"),Toast.LENGTH_LONG).show()
                    }
                }
            }.start()
            return
        }
        if(requestCode in 13..16){
            if(resultCode!=RESULT_OK || data==null){ playlist=null; return }
            val uri=data.data ?: data.clipData?.getItemAt(0)?.uri ?: return
            if(requestCode==15){
                playlist=uri
                android.app.AlertDialog.Builder(this).setMessage(t("playlistFolder"))
                    .setNegativeButton(t("cancel")){_,_->playlist=null}
                    .setPositiveButton(t("folderChoice")){_,_->
                        startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                            .putExtra(android.provider.DocumentsContract.EXTRA_INITIAL_URI,uri),16)
                    }.show()
                return
            }
            val play=Intent(this,PlaybackService::class.java).setData(uri)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .putExtra("folder",requestCode!=13)
            if(requestCode==13) play.clipData=data.clipData
            if(requestCode==16) play.clipData=ClipData.newRawUri("playlist",playlist ?: return)
            playlist=null
            startForegroundService(play)
            return
        }
    }
    override fun onStart() { super.onStart(); visible=true; media.start(); tick.run() }
    override fun onStop() {
        saveSettings(prefs,Lab.settings)
        visible=false
        media.stop()
        main.removeCallbacks(tick)
        if (!isChangingConfigurations && !LocalAudio.playing) Lab.stopDemo = true
        super.onStop()
    }
    override fun onDestroy() {
        unregisterReceiver(receiver)
        worker.shutdownNow()
        disconnect()
        if (!isChangingConfigurations && !LocalAudio.playing) Lab.stopDemo = true
        super.onDestroy()
    }
}
