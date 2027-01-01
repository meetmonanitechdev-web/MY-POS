package com.liverestro.live_restro

import android.Manifest
import android.annotation.SuppressLint
import android.app.PendingIntent
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothClass
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothGattCharacteristic
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothProfile
import android.bluetooth.BluetoothSocket
import android.bluetooth.le.ScanCallback
import android.bluetooth.le.ScanResult
import android.bluetooth.le.ScanSettings
import android.content.BroadcastReceiver
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfDocument
import androidx.core.content.FileProvider
import android.hardware.usb.UsbConstants
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbEndpoint
import android.hardware.usb.UsbInterface
import android.hardware.usb.UsbManager
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.print.PrintAttributes
import android.print.PrintManager
import android.provider.MediaStore
import android.speech.tts.TextToSpeech
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.InetSocketAddress
import java.net.Socket
import java.util.Locale
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity(), TextToSpeech.OnInitListener {
    private var tts: TextToSpeech? = null
    private var ttsReady = false
    private val pendingTexts = mutableListOf<String>()
    private var activePrintWebView: WebView? = null
    private var pendingBtPermissionAction: ((Boolean) -> Unit)? = null
    private var pendingUsbReceiver: BroadcastReceiver? = null
    private var pendingUsbTimeout: Runnable? = null
    private var pendingScanReceiver: BroadcastReceiver? = null
    private var pendingScanCallback: ScanCallback? = null
    private var pendingScanStopper: Runnable? = null
    private var pendingQrImageResult: MethodChannel.Result? = null
    private var pickingPhoto = false
    private var cachedBtAddress: String? = null
    private var cachedBtSocket: BluetoothSocket? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private val printExecutor = Executors.newSingleThreadExecutor()
    private val sppUuid: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

    companion object {
        private const val REQ_BT_PERMISSIONS = 4091
        private const val REQ_PICK_QR_IMAGE = 4092
        private const val ACTION_USB_PERMISSION = "com.liverestro.live_restro.USB_PERMISSION"

        private val PRINTER_BRIDGE_VIDS = setOf(
            0x1A86, // QinHeng CH340 / CH341
            0x10C4, // Silicon Labs CP210x
            0x067B, // Prolific PL2303
            0x0403, // FTDI
            0x0483, // STMicroelectronics POS
            0x0416, // Winbond / Xprinter
            0x0FE6, // Kontron / POS58
            0x04B8, // Epson
            0x0519, // Star Micronics
            0x1504, // Bixolon
            0x20D1, // GPrinter
            0x28E9, // GigaDevice
            0x1FC9, // NXP POS
            0x0525  // PLX
        )

        private val EXCLUDED_USB_CLASSES = setOf(
            UsbConstants.USB_CLASS_HUB,
            UsbConstants.USB_CLASS_HID,
            UsbConstants.USB_CLASS_MASS_STORAGE,
            UsbConstants.USB_CLASS_AUDIO,
            UsbConstants.USB_CLASS_VIDEO
        )
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        tts = TextToSpeech(this, this)
    }

    override fun onInit(status: Int) {
        if (status == TextToSpeech.SUCCESS) {
            val engine = tts ?: return
            val indianEn = Locale("en", "IN")
            val langRes = engine.setLanguage(indianEn)
            if (langRes == TextToSpeech.LANG_MISSING_DATA || langRes == TextToSpeech.LANG_NOT_SUPPORTED) {
                val usRes = engine.setLanguage(Locale.US)
                if (usRes == TextToSpeech.LANG_MISSING_DATA || usRes == TextToSpeech.LANG_NOT_SUPPORTED) {
                    engine.setLanguage(Locale.getDefault())
                }
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                engine.setAudioAttributes(
                    android.media.AudioAttributes.Builder()
                        .setUsage(android.media.AudioAttributes.USAGE_ASSISTANCE_ACCESSIBILITY)
                        .setContentType(android.media.AudioAttributes.CONTENT_TYPE_SPEECH)
                        .build()
                )
            }
            engine.setSpeechRate(0.95f)
            engine.setPitch(1.0f)
            ttsReady = true
            val queued = pendingTexts.toList()
            pendingTexts.clear()
            for (msg in queued) {
                engine.speak(
                    msg,
                    TextToSpeech.QUEUE_ADD,
                    null,
                    "liverestro_kds_${System.currentTimeMillis()}"
                )
            }
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_BT_PERMISSIONS) {
            val granted =
                grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
            val cb = pendingBtPermissionAction
            pendingBtPermissionAction = null
            cb?.invoke(granted)
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == REQ_PICK_QR_IMAGE) {
            val res = pendingQrImageResult
            pendingQrImageResult = null
            if (resultCode != RESULT_OK || data?.data == null) {
                res?.success(null)
                return
            }
            try {
                val uri = data.data!!
                if (pickingPhoto) {
                    val photo = readPhoto(uri)
                    res?.success(android.util.Base64.encodeToString(photo, android.util.Base64.NO_WRAP))
                    return
                }
                val bmp = contentResolver.openInputStream(uri)?.use { stream ->
                    android.graphics.BitmapFactory.decodeStream(stream)
                }
                if (bmp == null) {
                    res?.success(null)
                    return
                }
                val maxW = 280
                val scaled = if (bmp.width > maxW) {
                    val h = (bmp.height * maxW.toFloat() / bmp.width).toInt().coerceAtLeast(1)
                    android.graphics.Bitmap.createScaledBitmap(bmp, maxW, h, true)
                } else {
                    bmp
                }
                val baos = java.io.ByteArrayOutputStream()
                scaled.compress(android.graphics.Bitmap.CompressFormat.PNG, 95, baos)
                if (scaled !== bmp) scaled.recycle()
                bmp.recycle()
                val encoded = android.util.Base64.encodeToString(
                    baos.toByteArray(),
                    android.util.Base64.NO_WRAP
                )
                res?.success(encoded)
            } catch (_: Exception) {
                res?.success(null)
            }
        }
    }

    /** A photo as an upright JPEG, small enough to send and large enough to read its text. */
    private fun readPhoto(uri: android.net.Uri): ByteArray {
        val bounds = android.graphics.BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)!!.use {
            android.graphics.BitmapFactory.decodeStream(it, null, bounds)
        }
        val longSide = maxOf(bounds.outWidth, bounds.outHeight)
        val options = android.graphics.BitmapFactory.Options().apply {
            inSampleSize = 1
            while (longSide / inSampleSize > 4000) inSampleSize *= 2
        }
        val bmp = contentResolver.openInputStream(uri)!!.use {
            android.graphics.BitmapFactory.decodeStream(it, null, options)
        }!!
        val turn = contentResolver.openInputStream(uri)!!.use {
            when (android.media.ExifInterface(it).getAttributeInt(android.media.ExifInterface.TAG_ORIENTATION, 0)) {
                android.media.ExifInterface.ORIENTATION_ROTATE_90 -> 90f
                android.media.ExifInterface.ORIENTATION_ROTATE_180 -> 180f
                android.media.ExifInterface.ORIENTATION_ROTATE_270 -> 270f
                else -> 0f
            }
        }
        val scale = minOf(1f, 2400f / maxOf(bmp.width, bmp.height))
        val matrix = android.graphics.Matrix().apply {
            postScale(scale, scale)
            postRotate(turn)
        }
        val upright = android.graphics.Bitmap.createBitmap(bmp, 0, 0, bmp.width, bmp.height, matrix, true)
        val out = java.io.ByteArrayOutputStream()
        upright.compress(android.graphics.Bitmap.CompressFormat.JPEG, 85, out)
        return out.toByteArray()
    }

    private fun hasBtConnectPermission(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return ContextCompat.checkSelfPermission(
            this,
            Manifest.permission.BLUETOOTH_CONNECT
        ) == PackageManager.PERMISSION_GRANTED
    }

    private fun hasBtScanPermission(): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.BLUETOOTH_SCAN
            ) == PackageManager.PERMISSION_GRANTED
        } else {
            ContextCompat.checkSelfPermission(
                this,
                Manifest.permission.ACCESS_FINE_LOCATION
            ) == PackageManager.PERMISSION_GRANTED
        }
    }

    private fun ensureBluetoothPermission(requireScan: Boolean = false, onReady: (Boolean) -> Unit) {
        val needed = mutableListOf<String>()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            if (!hasBtConnectPermission()) needed.add(Manifest.permission.BLUETOOTH_CONNECT)
            if (requireScan && !hasBtScanPermission()) needed.add(Manifest.permission.BLUETOOTH_SCAN)
        } else if (requireScan && !hasBtScanPermission()) {
            needed.add(Manifest.permission.ACCESS_FINE_LOCATION)
        }
        if (needed.isEmpty()) {
            onReady(true)
            return
        }
        pendingBtPermissionAction = onReady
        ActivityCompat.requestPermissions(this, needed.toTypedArray(), REQ_BT_PERMISSIONS)
    }

    private fun bluetoothAdapter(): BluetoothAdapter? {
        val manager = getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager
        return manager?.adapter
    }

    private fun transportLabel(device: BluetoothDevice): String {
        return try {
            when (device.type) {
                BluetoothDevice.DEVICE_TYPE_LE -> "ble"
                BluetoothDevice.DEVICE_TYPE_DUAL -> "dual"
                BluetoothDevice.DEVICE_TYPE_CLASSIC -> "classic"
                else -> "unknown"
            }
        } catch (_: SecurityException) {
            "unknown"
        }
    }

    private fun isLikelyBluetoothPrinter(device: BluetoothDevice, explicitName: String? = null): Boolean {
        return try {
            val major = device.bluetoothClass?.majorDeviceClass
            if (major == BluetoothClass.Device.Major.IMAGING) return true
            val name = (explicitName ?: device.name ?: "").lowercase(Locale.US)
            val keywords = listOf(
                "print", "pos", "thermal", "mtp", "rpp", "xp-", "xp", "xprinter",
                "zj-", "gooj", "star", "epson", "tm-", "tvs", "gp-", "pt-",
                "rongta", "everycom", "shreyans", "bluprint", "niyama", "mpt",
                "hc-05", "hc-06", "spp", "dual-spp", "innerprinter", "bixolon",
                "citizen", "seiko", "zebra", "sunmi", "imin", "mht", "caysn",
                "58mm", "80mm", "bt58", "bt80", "pos58", "pos80", "table_"
            )
            if (keywords.any { name.contains(it) }) return true
            if (major == BluetoothClass.Device.Major.AUDIO_VIDEO ||
                major == BluetoothClass.Device.Major.PHONE ||
                major == BluetoothClass.Device.Major.COMPUTER
            ) {
                return false
            }
            val uuidPrefixes = listOf("00001101", "000018f0", "e5b152ed", "e7810a71", "49535343", "0000ff00", "0000ae30")
            device.uuids?.any { p ->
                val s = p.uuid.toString().lowercase(Locale.US)
                uuidPrefixes.any { s.startsWith(it) }
            } == true
        } catch (_: SecurityException) {
            false
        }
    }

    private fun findUsbBestInterface(device: UsbDevice): Pair<UsbInterface, UsbEndpoint>? {
        val allInterfaces = (0 until device.interfaceCount).map { device.getInterface(it) }
        val ordered = allInterfaces
            .filter { it.interfaceClass !in EXCLUDED_USB_CLASSES }
            .sortedBy { intf ->
                when (intf.interfaceClass) {
                    UsbConstants.USB_CLASS_PRINTER -> 0
                    UsbConstants.USB_CLASS_CDC_DATA -> 1
                    UsbConstants.USB_CLASS_VENDOR_SPEC -> 2
                    UsbConstants.USB_CLASS_COMM -> 3
                    else -> 4
                }
            }
        for (intf in ordered) {
            for (epIdx in 0 until intf.endpointCount) {
                val ep = intf.getEndpoint(epIdx)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_BULK &&
                    ep.direction == UsbConstants.USB_DIR_OUT
                ) {
                    return intf to ep
                }
            }
        }
        // Interrupt OUT fallback for a few compact printer bridges
        for (intf in ordered) {
            for (epIdx in 0 until intf.endpointCount) {
                val ep = intf.getEndpoint(epIdx)
                if (ep.type == UsbConstants.USB_ENDPOINT_XFER_INT &&
                    ep.direction == UsbConstants.USB_DIR_OUT
                ) {
                    return intf to ep
                }
            }
        }
        return null
    }

    private fun isUsbLikelyPrinter(device: UsbDevice, matched: Pair<UsbInterface, UsbEndpoint>?): Boolean {
        if (device.deviceClass == UsbConstants.USB_CLASS_PRINTER) return true
        if (device.vendorId in PRINTER_BRIDGE_VIDS) return true
        val cls = matched?.first?.interfaceClass ?: return false
        return cls == UsbConstants.USB_CLASS_PRINTER ||
            cls == UsbConstants.USB_CLASS_CDC_DATA ||
            cls == UsbConstants.USB_CLASS_VENDOR_SPEC
    }

    private fun usbLabel(device: UsbDevice): String {
        val raw = "${device.manufacturerName ?: ""} ${device.productName ?: ""}".trim()
        if (raw.isNotEmpty()) return raw
        if (device.vendorId in PRINTER_BRIDGE_VIDS) return "USB Serial Thermal Printer"
        return "USB Device (${device.vendorId.toString(16).uppercase(Locale.US)})"
    }

    private fun requestUsbPermissionAndRun(
        usbManager: UsbManager,
        device: UsbDevice,
        onResult: (Boolean) -> Unit
    ) {
        if (usbManager.hasPermission(device)) {
            onResult(true)
            return
        }
        unregisterUsbReceiver()
        val done = AtomicBoolean(false)
        fun complete(granted: Boolean) {
            if (!done.compareAndSet(false, true)) return
            unregisterUsbReceiver()
            onResult(granted)
        }

        val timeoutRunnable = Runnable {
            complete(usbManager.hasPermission(device))
        }
        pendingUsbTimeout = timeoutRunnable
        mainHandler.postDelayed(timeoutRunnable, 15000)

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                if (intent?.action != ACTION_USB_PERMISSION) return
                val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                complete(granted || usbManager.hasPermission(device))
            }
        }
        pendingUsbReceiver = receiver
        ContextCompat.registerReceiver(
            this,
            receiver,
            IntentFilter(ACTION_USB_PERMISSION),
            ContextCompat.RECEIVER_EXPORTED
        )
        val permIntent = Intent(ACTION_USB_PERMISSION).apply {
            setPackage(packageName)
        }
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val pi = PendingIntent.getBroadcast(this, 0, permIntent, flags)
        usbManager.requestPermission(device, pi)
    }

    private fun unregisterUsbReceiver() {
        pendingUsbTimeout?.let { mainHandler.removeCallbacks(it) }
        pendingUsbTimeout = null
        val r = pendingUsbReceiver ?: return
        pendingUsbReceiver = null
        try {
            unregisterReceiver(r)
        } catch (_: Exception) {
        }
    }

    private fun stopOngoingBtScan() {
        pendingScanStopper?.let { mainHandler.removeCallbacks(it) }
        pendingScanStopper = null

        val r = pendingScanReceiver
        pendingScanReceiver = null
        if (r != null) {
            try {
                unregisterReceiver(r)
            } catch (_: Exception) {
            }
        }

        val adapter = bluetoothAdapter()
        val leCb = pendingScanCallback
        pendingScanCallback = null
        if (leCb != null && hasBtScanPermission()) {
            try {
                adapter?.bluetoothLeScanner?.stopScan(leCb)
            } catch (_: Exception) {
            }
        }
        if (adapter != null && hasBtScanPermission()) {
            try {
                if (adapter.isDiscovering) adapter.cancelDiscovery()
            } catch (_: Exception) {
            }
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.liverestro/voice")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "speak" -> {
                        val text = (call.argument<String>("text") ?: "").trim()
                        if (text.isNotEmpty()) {
                            runOnUiThread {
                                if (ttsReady && tts != null) {
                                    tts?.speak(
                                        text,
                                        TextToSpeech.QUEUE_ADD,
                                        null,
                                        "liverestro_kds_${System.currentTimeMillis()}"
                                    )
                                } else {
                                    if (pendingTexts.size >= 5) {
                                        pendingTexts.removeAt(0)
                                    }
                                    pendingTexts.add(text)
                                    if (tts == null) {
                                        tts = TextToSpeech(this, this)
                                    }
                                }
                            }
                        }
                        result.success(true)
                    }
                    "stop" -> {
                        runOnUiThread {
                            pendingTexts.clear()
                            tts?.stop()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.liverestro/share")
            .setMethodCallHandler { call, result ->
                val rawPhone = (call.argument<String>("phone") ?: "").filter { it.isDigit() }
                val message = call.argument<String>("message") ?: ""
                when (call.method) {
                    "openWhatsApp" -> {
                        val waPhone = if (rawPhone.length == 10) "91$rawPhone" else rawPhone
                        val encoded = android.net.Uri.encode(message)
                        val waUri = android.net.Uri.parse("https://wa.me/$waPhone?text=$encoded")
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, waUri).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            try {
                                val fallback = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, message)
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(Intent.createChooser(fallback, "Send E-Bill"))
                                result.success(true)
                            } catch (e: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "sendPdfEBill" -> {
                        val billNumber = call.argument<String>("billNumber") ?: "BILL"
                        val tokenNumber = call.argument<String>("tokenNumber") ?: ""
                        val dateStr = call.argument<String>("dateStr") ?: ""
                        val timeStr = call.argument<String>("timeStr") ?: ""
                        val restaurantName = call.argument<String>("restaurantName") ?: "LiveRestro"
                        val restaurantTagline = call.argument<String>("restaurantTagline") ?: ""
                        val restaurantAddress = call.argument<String>("restaurantAddress") ?: ""
                        val restaurantPhone = call.argument<String>("restaurantPhone") ?: ""
                        val restaurantGstin = call.argument<String>("restaurantGstin") ?: ""
                        val restaurantFssai = call.argument<String>("restaurantFssai") ?: ""
                        val restaurantFooter = call.argument<String>("restaurantFooter") ?: "THANK YOU, VISIT AGAIN!"
                        val paymentQrBase64 = call.argument<String>("paymentQrBase64") ?: ""
                        val qrLabel = call.argument<String>("qrLabel") ?: "SCAN TO PAY"
                        val upiId = call.argument<String>("upiId") ?: ""
                        val tableName = call.argument<String>("tableName") ?: ""
                        val orderType = call.argument<String>("orderType") ?: ""
                        val customerName = call.argument<String>("customerName") ?: ""
                        val subtotal = call.argument<Double>("subtotal") ?: 0.0
                        val discount = call.argument<Double>("discount") ?: 0.0
                        val tax = call.argument<Double>("tax") ?: 0.0
                        val cgstPercent = call.argument<Double>("cgstPercent") ?: 2.5
                        val sgstPercent = call.argument<Double>("sgstPercent") ?: 2.5
                        val roundOff = call.argument<Double>("roundOff") ?: 0.0
                        val total = call.argument<Double>("total") ?: 0.0
                        val paymentStatus = call.argument<String>("paymentStatus") ?: ""
                        val paymentMode = call.argument<String>("paymentMode") ?: ""
                        val payment = call.argument<String>("payment") ?: ""
                        @Suppress("UNCHECKED_CAST")
                        val items = call.argument<List<Map<String, Any?>>>("items") ?: emptyList()
                        try {
                            val pdfFile = generateEBillPdfFile(
                                billNumber = billNumber,
                                tokenNumber = tokenNumber,
                                dateStr = dateStr,
                                timeStr = timeStr,
                                restaurantName = restaurantName,
                                restaurantTagline = restaurantTagline,
                                restaurantAddress = restaurantAddress,
                                restaurantPhone = restaurantPhone,
                                restaurantGstin = restaurantGstin,
                                restaurantFssai = restaurantFssai,
                                restaurantFooter = restaurantFooter,
                                paymentQrBase64 = paymentQrBase64,
                                qrLabel = qrLabel,
                                upiId = upiId,
                                tableName = tableName,
                                orderType = orderType,
                                customerName = customerName,
                                items = items,
                                subtotal = subtotal,
                                discount = discount,
                                tax = tax,
                                cgstPercent = cgstPercent,
                                sgstPercent = sgstPercent,
                                roundOff = roundOff,
                                total = total,
                                paymentStatus = paymentStatus,
                                paymentMode = paymentMode,
                                payment = payment
                            )
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                pdfFile
                            )
                            val waPhone = if (rawPhone.length == 10) "91$rawPhone" else rawPhone
                            val waPkg = listOf("com.whatsapp", "com.whatsapp.w4b").firstOrNull { pkg ->
                                try {
                                    packageManager.getPackageInfo(pkg, 0)
                                    true
                                } catch (_: Exception) {
                                    false
                                }
                            }
                            val sendIntent = Intent(Intent.ACTION_SEND).apply {
                                type = "application/pdf"
                                putExtra(Intent.EXTRA_STREAM, uri)
                                putExtra(Intent.EXTRA_TEXT, message)
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                if (waPkg != null) {
                                    setPackage(waPkg)
                                    if (waPhone.isNotEmpty()) {
                                        putExtra("jid", "$waPhone@s.whatsapp.net")
                                    }
                                }
                            }
                            if (waPkg != null) {
                                startActivity(sendIntent)
                            } else {
                                startActivity(Intent.createChooser(sendIntent, "Send E-Bill PDF").apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                })
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "openSms" -> {
                        try {
                            val smsUri = android.net.Uri.parse("smsto:$rawPhone")
                            val intent = Intent(Intent.ACTION_SENDTO, smsUri).apply {
                                putExtra("sms_body", message)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "pickImageBase64" -> {
                        pendingQrImageResult?.success(null)
                        pendingQrImageResult = result
                        pickingPhoto = call.argument<Boolean>("photo") == true
                        try {
                            val intent = Intent(Intent.ACTION_GET_CONTENT).apply {
                                type = "image/*"
                                addCategory(Intent.CATEGORY_OPENABLE)
                            }
                            @Suppress("DEPRECATION")
                            startActivityForResult(
                                Intent.createChooser(
                                    intent,
                                    if (pickingPhoto) "Select a photo of the bill" else "Select Payment QR Code"
                                ),
                                REQ_PICK_QR_IMAGE
                            )
                        } catch (_: Exception) {
                            pendingQrImageResult = null
                            result.success(null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.liverestro/prefs")
            .setMethodCallHandler { call, result ->
                val prefs = applicationContext.getSharedPreferences(
                    "liverestro_prefs",
                    Context.MODE_PRIVATE
                )
                when (call.method) {
                    "getString" -> {
                        val key = call.argument<String>("key")
                        result.success(if (key == null) null else prefs.getString(key, null))
                    }
                    "setString" -> {
                        val key = call.argument<String>("key")
                        val value = call.argument<String>("value")
                        if (key != null) {
                            val editor = prefs.edit()
                            if (value == null) editor.remove(key) else editor.putString(key, value)
                            editor.apply()
                        }
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.liverestro/downloads")
            .setMethodCallHandler { call, result ->
                if (call.method == "saveToDownloads") {
                    val filename = call.argument<String>("filename") ?: "report.csv"
                    val bytes = call.argument<ByteArray>("bytes") ?: ByteArray(0)
                    val mimeType = call.argument<String>("mimeType") ?: "text/csv"
                    try {
                        val savedLocation = saveFileToDownloads(filename, bytes, mimeType)
                        result.success(savedLocation)
                    } catch (e: Exception) {
                        result.error("FILE_SAVE_ERROR", e.message, null)
                    }
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.liverestro/printer")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getPrinterDiagnostics" -> {
                        val adapter = bluetoothAdapter()
                        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
                        var pairedCount = 0
                        var pairedPrinterCount = 0
                        if (adapter != null && hasBtConnectPermission()) {
                            try {
                                val bonded = adapter.bondedDevices ?: emptySet()
                                pairedCount = bonded.size
                                pairedPrinterCount = bonded.count { isLikelyBluetoothPrinter(it) }
                            } catch (_: SecurityException) {
                            }
                        }
                        val allUsb = usbManager?.deviceList?.values?.toList() ?: emptyList()
                        val usbPrinterCount = allUsb.count { dev ->
                            isUsbLikelyPrinter(dev, findUsbBestInterface(dev))
                        }
                        val usbSummary = allUsb.firstOrNull()?.let { usbLabel(it) } ?: ""
                        result.success(
                            mapOf(
                                "bluetoothSupported" to (adapter != null),
                                "bluetoothEnabled" to (adapter?.isEnabled == true),
                                "btConnectGranted" to hasBtConnectPermission(),
                                "btScanGranted" to hasBtScanPermission(),
                                "pairedCount" to pairedCount,
                                "pairedPrinterCount" to pairedPrinterCount,
                                "usbHostSupported" to (usbManager != null),
                                "usbCount" to allUsb.size,
                                "usbPrinterCount" to usbPrinterCount,
                                "usbSummary" to usbSummary
                            )
                        )
                    }
                    "listBluetoothPrinters" -> {
                        ensureBluetoothPermission(requireScan = false) { granted ->
                            if (!granted) {
                                result.success(emptyList<Map<String, Any>>())
                                return@ensureBluetoothPermission
                            }
                            try {
                                val adapter = bluetoothAdapter()
                                val paired = adapter?.bondedDevices?.map { dev ->
                                    mapOf(
                                        "name" to (dev.name ?: "Bluetooth Printer"),
                                        "address" to dev.address,
                                        "isPrinter" to isLikelyBluetoothPrinter(dev),
                                        "paired" to true,
                                        "transport" to transportLabel(dev)
                                    )
                                }?.sortedByDescending { it["isPrinter"] == true } ?: emptyList()
                                result.success(paired)
                            } catch (_: SecurityException) {
                                result.success(emptyList<Map<String, Any>>())
                            }
                        }
                    }
                    "scanBluetoothPrinters" -> {
                        ensureBluetoothPermission(requireScan = true) { granted ->
                            val adapter = bluetoothAdapter()
                            if (!granted || adapter == null || !adapter.isEnabled) {
                                result.success(emptyList<Map<String, Any>>())
                                return@ensureBluetoothPermission
                            }
                            startCombinedBtScan(adapter, result)
                        }
                    }
                    "pairBluetoothDevice" -> {
                        val address = call.argument<String>("address") ?: ""
                        ensureBluetoothPermission(requireScan = false) { granted ->
                            if (!granted || address.isEmpty()) {
                                result.success(false)
                                return@ensureBluetoothPermission
                            }
                            try {
                                val dev = bluetoothAdapter()?.getRemoteDevice(address)
                                if (dev == null) {
                                    result.success(false)
                                } else if (dev.bondState == BluetoothDevice.BOND_BONDED) {
                                    result.success(true)
                                } else {
                                    result.success(dev.createBond())
                                }
                            } catch (_: Exception) {
                                result.success(false)
                            }
                        }
                    }
                    "printBluetooth" -> {
                        val address = call.argument<String>("address") ?: ""
                        val bytes = call.argument<ByteArray>("bytes")
                        if (address.isEmpty() || bytes == null || bytes.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "No Bluetooth printer selected"))
                            return@setMethodCallHandler
                        }
                        ensureBluetoothPermission(requireScan = false) { granted ->
                            if (!granted) {
                                result.success(mapOf("ok" to false, "error" to "Allow Nearby Devices permission in Android Settings"))
                                return@ensureBluetoothPermission
                            }
                            printExecutor.execute {
                                val resp = sendBluetoothEscPos(address, bytes)
                                runOnUiThread { result.success(resp) }
                            }
                        }
                    }
                    "listUsbPrinters" -> {
                        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
                        if (usbManager == null) {
                            result.success(emptyList<Map<String, Any>>())
                            return@setMethodCallHandler
                        }
                        val devices = usbManager.deviceList.values.mapNotNull { dev ->
                            val epPair = findUsbBestInterface(dev)
                            val likely = isUsbLikelyPrinter(dev, epPair)
                            // Include matched printers/bridges, plus any non-excluded USB device so user sees what Android sees.
                            if (epPair == null && dev.deviceClass in EXCLUDED_USB_CLASSES) {
                                return@mapNotNull null
                            }
                            mapOf(
                                "deviceName" to dev.deviceName,
                                "productName" to usbLabel(dev),
                                "vendorId" to dev.vendorId,
                                "productId" to dev.productId,
                                "isPrinter" to likely
                            )
                        }.sortedByDescending { it["isPrinter"] == true }
                        result.success(devices)
                    }
                    "printUsb" -> {
                        val vendorId = call.argument<Int>("vendorId") ?: 0
                        val productId = call.argument<Int>("productId") ?: 0
                        val deviceName = call.argument<String>("deviceName") ?: ""
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Empty receipt payload"))
                            return@setMethodCallHandler
                        }
                        val usbManager = getSystemService(Context.USB_SERVICE) as? UsbManager
                        if (usbManager == null) {
                            result.success(mapOf("ok" to false, "error" to "USB host is not supported on this device"))
                            return@setMethodCallHandler
                        }
                        val allUsb = usbManager.deviceList.values.toList()
                        val target = allUsb.firstOrNull { dev ->
                            (deviceName.isNotEmpty() && dev.deviceName == deviceName) ||
                                (vendorId != 0 && productId != 0 && dev.vendorId == vendorId && dev.productId == productId)
                        } ?: allUsb.firstOrNull { dev ->
                            isUsbLikelyPrinter(dev, findUsbBestInterface(dev))
                        } ?: allUsb.firstOrNull { dev ->
                            findUsbBestInterface(dev) != null
                        }
                        if (target == null) {
                            result.success(mapOf("ok" to false, "error" to "No USB Type-C / OTG printer detected. Check cable & enable OTG in phone Settings."))
                            return@setMethodCallHandler
                        }
                        requestUsbPermissionAndRun(usbManager, target) { granted ->
                            if (!granted) {
                                result.success(mapOf("ok" to false, "error" to "USB printer permission denied or timed out"))
                                return@requestUsbPermissionAndRun
                            }
                            printExecutor.execute {
                                val resp = sendUsbEscPos(usbManager, target, bytes)
                                runOnUiThread { result.success(resp) }
                            }
                        }
                    }
                    "printTcp" -> {
                        val host = call.argument<String>("host") ?: ""
                        val port = call.argument<Int>("port") ?: 9100
                        val bytes = call.argument<ByteArray>("bytes")
                        if (host.isEmpty() || bytes == null || bytes.isEmpty()) {
                            result.success(mapOf("ok" to false, "error" to "Printer LAN IP is empty"))
                            return@setMethodCallHandler
                        }
                        printExecutor.execute {
                            val resp = sendTcpEscPos(host, port, bytes)
                            runOnUiThread { result.success(resp) }
                        }
                    }
                    "printHtml" -> {
                        val html = call.argument<String>("html") ?: ""
                        val jobName = call.argument<String>("jobName") ?: "LiveRestro Receipt"
                        val paperSize = call.argument<String>("paperSize") ?: "A5"
                        if (html.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        printHtmlReceipt(html, jobName, paperSize)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    @SuppressLint("MissingPermission")
    private fun startCombinedBtScan(adapter: BluetoothAdapter, result: MethodChannel.Result) {
        stopOngoingBtScan()
        val found = linkedMapOf<String, MutableMap<String, Any>>()

        try {
            adapter.bondedDevices?.forEach { dev ->
                found[dev.address] = mutableMapOf(
                    "name" to (dev.name ?: "Bluetooth Device"),
                    "address" to dev.address,
                    "isPrinter" to isLikelyBluetoothPrinter(dev),
                    "paired" to true,
                    "transport" to transportLabel(dev)
                )
            }
        } catch (_: SecurityException) {
        }

        val finished = AtomicBoolean(false)
        fun finishScan() {
            if (!finished.compareAndSet(false, true)) return
            stopOngoingBtScan()
            val list = found.values
                .sortedWith(
                    compareByDescending<Map<String, Any>> { it["isPrinter"] == true }
                        .thenByDescending { it["paired"] == true }
                        .thenBy { (it["name"] ?: "").toString().lowercase(Locale.US) }
                )
            result.success(list)
        }

        val receiver = object : BroadcastReceiver() {
            override fun onReceive(ctx: Context?, intent: Intent?) {
                if (intent?.action != BluetoothDevice.ACTION_FOUND) return
                val dev: BluetoothDevice? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE, BluetoothDevice::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(BluetoothDevice.EXTRA_DEVICE)
                }
                if (dev == null || dev.address.isNullOrEmpty()) return
                val rName = try {
                    dev.name ?: intent.getStringExtra(BluetoothDevice.EXTRA_NAME)
                } catch (_: SecurityException) {
                    null
                }
                if (rName.isNullOrBlank() && found[dev.address] != null) return
                val displayName = rName?.takeIf { it.isNotBlank() } ?: "Bluetooth (${dev.address.takeLast(5)})"
                val existing = found[dev.address]
                val paired = existing?.get("paired") == true || try {
                    dev.bondState == BluetoothDevice.BOND_BONDED
                } catch (_: SecurityException) {
                    false
                }
                found[dev.address] = mutableMapOf(
                    "name" to displayName,
                    "address" to dev.address,
                    "isPrinter" to isLikelyBluetoothPrinter(dev, displayName),
                    "paired" to paired,
                    "transport" to transportLabel(dev)
                )
            }
        }
        pendingScanReceiver = receiver
        ContextCompat.registerReceiver(
            this,
            receiver,
            IntentFilter(BluetoothDevice.ACTION_FOUND),
            ContextCompat.RECEIVER_EXPORTED
        )

        val leCb = object : ScanCallback() {
            override fun onScanResult(callbackType: Int, scanResult: ScanResult?) {
                val dev = scanResult?.device ?: return
                val addr = dev.address ?: return
                val recName = scanResult.scanRecord?.deviceName ?: try {
                    dev.name
                } catch (_: SecurityException) {
                    null
                }
                val likelyUuid = scanResult.scanRecord?.serviceUuids?.any { pu ->
                    val u = pu.uuid.toString().lowercase(Locale.US)
                    u.startsWith("000018f0") || u.startsWith("e5b152ed") ||
                        u.startsWith("0000ff00") || u.startsWith("0000ae30") ||
                        u.startsWith("e7810a71") || u.startsWith("49535343")
                } == true
                if (recName.isNullOrBlank() && !likelyUuid) return
                val name = recName?.takeIf { it.isNotBlank() } ?: "BLE Printer (${addr.takeLast(5)})"
                val paired = found[addr]?.get("paired") == true || try {
                    dev.bondState == BluetoothDevice.BOND_BONDED
                } catch (_: SecurityException) {
                    false
                }
                found[addr] = mutableMapOf(
                    "name" to name,
                    "address" to addr,
                    "isPrinter" to (likelyUuid || isLikelyBluetoothPrinter(dev, name)),
                    "paired" to paired,
                    "transport" to (if (dev.type == BluetoothDevice.DEVICE_TYPE_DUAL) "dual" else "ble")
                )
            }
        }
        pendingScanCallback = leCb

        try {
            if (adapter.isDiscovering) adapter.cancelDiscovery()
            adapter.startDiscovery()
        } catch (_: Exception) {
        }
        try {
            val settings = ScanSettings.Builder()
                .setScanMode(ScanSettings.SCAN_MODE_LOW_LATENCY)
                .build()
            adapter.bluetoothLeScanner?.startScan(null, settings, leCb)
        } catch (_: Exception) {
        }

        val stopper = Runnable { finishScan() }
        pendingScanStopper = stopper
        mainHandler.postDelayed(stopper, 4500)
    }

    @SuppressLint("MissingPermission")
    private fun openBluetoothSocketWithFastFail(device: BluetoothDevice): BluetoothSocket {
        // Insecure RFCOMM first works cleanly on thermal printers (avoids PIN dialogs); fallback once if handshake fails quickly.
        val attempts: List<() -> BluetoothSocket> = listOf(
            { device.createInsecureRfcommSocketToServiceRecord(sppUuid) },
            { device.createRfcommSocketToServiceRecord(sppUuid) },
            {
                val m = device.javaClass.getMethod("createRfcommSocket", Int::class.javaPrimitiveType)
                m.invoke(device, 1) as BluetoothSocket
            }
        )
        var lastErr: Exception? = null
        for ((idx, creator) in attempts.withIndex()) {
            var socket: BluetoothSocket? = null
            val startedMs = System.currentTimeMillis()
            try {
                socket = creator()
                socket.connect()
                return socket
            } catch (e: Exception) {
                lastErr = e
                try {
                    socket?.close()
                } catch (_: Exception) {
                }
                val elapsedMs = System.currentTimeMillis() - startedMs
                // If hardware took >4.5s (PAGE_TIMEOUT: printer is powered OFF or out of range), stop retrying immediately.
                if (idx == 0 && elapsedMs >= 4500) {
                    throw e
                }
            }
        }
        throw lastErr ?: IOException("Unable to connect to Bluetooth printer")
    }

    private fun closeCachedBtSocket() {
        try {
            cachedBtSocket?.close()
        } catch (_: Exception) {
        }
        cachedBtSocket = null
        cachedBtAddress = null
    }

    private fun writeBtChunked(socket: BluetoothSocket, bytes: ByteArray) {
        val out = socket.outputStream
        val chunkSize = 64
        var offset = 0
        while (offset < bytes.size) {
            val len = minOf(chunkSize, bytes.size - offset)
            out.write(bytes, offset, len)
            out.flush()
            offset += len
            if (offset < bytes.size) Thread.sleep(35)
        }
        Thread.sleep(450)
    }

    @SuppressLint("MissingPermission")
    private fun findBleWriteCharacteristic(gatt: BluetoothGatt): BluetoothGattCharacteristic? {
        val preferredPrefixes = listOf("e5b152ed", "000018f0", "e7810a71", "49535343", "0000ff00", "0000ae30", "0000abf0")
        val orderedServices = gatt.services.sortedBy { svc ->
            val u = svc.uuid.toString().lowercase(Locale.US)
            val idx = preferredPrefixes.indexOfFirst { u.startsWith(it) }
            if (idx >= 0) idx else 99
        }
        for (svc in orderedServices) {
            val su = svc.uuid.toString().lowercase(Locale.US)
            if (su.startsWith("00001800") || su.startsWith("00001801")) continue
            for (ch in svc.characteristics) {
                val p = ch.properties
                if ((p and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0 ||
                    (p and BluetoothGattCharacteristic.PROPERTY_WRITE) != 0
                ) {
                    return ch
                }
            }
        }
        return null
    }

    @SuppressLint("MissingPermission")
    private fun sendBleEscPos(device: BluetoothDevice, bytes: ByteArray): Map<String, Any> {
        val latch = CountDownLatch(1)
        var connectedGatt: BluetoothGatt? = null
        var errMsg: String? = null
        val ok = AtomicBoolean(false)
        val negotiatedChunk = java.util.concurrent.atomic.AtomicInteger(20)

        val callback = object : BluetoothGattCallback() {
            override fun onConnectionStateChange(gatt: BluetoothGatt, status: Int, newState: Int) {
                if (newState == BluetoothProfile.STATE_CONNECTED) {
                    gatt.requestMtu(185)
                    gatt.discoverServices()
                } else if (newState == BluetoothProfile.STATE_DISCONNECTED) {
                    if (!ok.get() && errMsg == null) {
                        errMsg = "BLE printer disconnected (status $status)"
                    }
                    latch.countDown()
                }
            }

            override fun onMtuChanged(gatt: BluetoothGatt, mtu: Int, status: Int) {
                if (status == BluetoothGatt.GATT_SUCCESS && mtu > 23) {
                    negotiatedChunk.set((mtu - 3).coerceIn(20, 180))
                }
            }

            override fun onServicesDiscovered(gatt: BluetoothGatt, status: Int) {
                if (status != BluetoothGatt.GATT_SUCCESS) {
                    errMsg = "BLE service discovery failed ($status)"
                    latch.countDown()
                    return
                }
                val ch = findBleWriteCharacteristic(gatt)
                if (ch == null) {
                    errMsg = "No writable BLE print characteristic on device"
                    latch.countDown()
                    return
                }
                Thread {
                    try {
                        val useNoResp =
                            (ch.properties and BluetoothGattCharacteristic.PROPERTY_WRITE_NO_RESPONSE) != 0
                        val writeType = if (useNoResp) {
                            BluetoothGattCharacteristic.WRITE_TYPE_NO_RESPONSE
                        } else {
                            BluetoothGattCharacteristic.WRITE_TYPE_DEFAULT
                        }
                        var offset = 0
                        while (offset < bytes.size) {
                            val chunkSize = negotiatedChunk.get()
                            val len = minOf(chunkSize, bytes.size - offset)
                            val slice = bytes.copyOfRange(offset, offset + len)
                            val sent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                                gatt.writeCharacteristic(ch, slice, writeType) == 0
                            } else {
                                @Suppress("DEPRECATION")
                                ch.writeType = writeType
                                @Suppress("DEPRECATION")
                                ch.value = slice
                                @Suppress("DEPRECATION")
                                gatt.writeCharacteristic(ch)
                            }
                            if (!sent) {
                                Thread.sleep(25)
                                continue
                            }
                            offset += len
                            Thread.sleep(if (useNoResp) 10 else 16)
                        }
                        Thread.sleep(450)
                        ok.set(true)
                    } catch (e: Exception) {
                        errMsg = "BLE write failed: ${e.message ?: "unknown"}"
                    } finally {
                        latch.countDown()
                    }
                }.start()
            }
        }

        try {
            connectedGatt = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                device.connectGatt(this, false, callback, BluetoothDevice.TRANSPORT_LE)
            } else {
                device.connectGatt(this, false, callback)
            }
            latch.await(35, TimeUnit.SECONDS)
        } catch (e: Exception) {
            errMsg = e.message ?: "BLE connection error"
        } finally {
            try {
                connectedGatt?.disconnect()
                connectedGatt?.close()
            } catch (_: Exception) {
            }
        }

        return if (ok.get()) {
            mapOf("ok" to true)
        } else {
            mapOf("ok" to false, "error" to (errMsg ?: "BLE printer unreachable"))
        }
    }

    private fun sendBluetoothEscPos(address: String, bytes: ByteArray): Map<String, Any> {
        val adapter = bluetoothAdapter()
            ?: return mapOf("ok" to false, "error" to "Bluetooth is not supported on this phone")
        if (!adapter.isEnabled) {
            closeCachedBtSocket()
            return mapOf("ok" to false, "error" to "Bluetooth is OFF — turn ON Bluetooth and power on the printer")
        }
        var targetDevice: BluetoothDevice? = null
        return try {
            if (hasBtScanPermission()) {
                try {
                    if (adapter.isDiscovering) adapter.cancelDiscovery()
                } catch (_: SecurityException) {
                }
            }
            val device = adapter.getRemoteDevice(address)
            targetDevice = device

            if (device.type == BluetoothDevice.DEVICE_TYPE_LE) {
                return sendBleEscPos(device, bytes)
            }

            // Use existing live socket if open; retry fresh only when stale cached socket fails.
            val existing = cachedBtSocket
            if (existing != null && cachedBtAddress == address && existing.isConnected) {
                try {
                    writeBtChunked(existing, bytes)
                    return mapOf("ok" to true)
                } catch (_: Exception) {
                    closeCachedBtSocket()
                    Thread.sleep(200)
                }
            } else {
                closeCachedBtSocket()
            }

            val fresh = openBluetoothSocketWithFastFail(device)
            cachedBtAddress = address
            cachedBtSocket = fresh
            writeBtChunked(fresh, bytes)
            mapOf("ok" to true)
        } catch (e: SecurityException) {
            closeCachedBtSocket()
            mapOf("ok" to false, "error" to "Bluetooth permission required: ${e.message ?: "denied"}")
        } catch (e: Exception) {
            closeCachedBtSocket()
            val dev = targetDevice
            if (dev != null && dev.type == BluetoothDevice.DEVICE_TYPE_DUAL) {
                val bleAttempt = sendBleEscPos(dev, bytes)
                if (bleAttempt["ok"] == true) return bleAttempt
            }
            val pName = try {
                dev?.name?.takeIf { it.isNotBlank() } ?: address
            } catch (_: SecurityException) {
                address
            }
            mapOf(
                "ok" to false,
                "error" to "$pName unreachable — make sure printer is powered ON, nearby, and paired"
            )
        }
    }

    private fun initUsbSerialBridge(conn: UsbDeviceConnection, device: UsbDevice, intf: UsbInterface) {
        if (intf.interfaceClass == UsbConstants.USB_CLASS_PRINTER) return
        try {
            when (device.vendorId) {
                0x1A86 -> {
                    // CH340/CH341 @ 9600 8N1
                    conn.controlTransfer(0x40, 0xA1, 0x0000, 0, null, 0, 300)
                    conn.controlTransfer(0x40, 0x9A, 0x1312, 0xB202, null, 0, 300)
                    conn.controlTransfer(0x40, 0x9A, 0x0F2C, 0x0008, null, 0, 300)
                    conn.controlTransfer(0x40, 0x9A, 0x2518, 0x00C3, null, 0, 300)
                    conn.controlTransfer(0x40, 0xA4, 0x009F, 0, null, 0, 300)
                }
                0x10C4 -> {
                    // CP210x @ 9600 8N1
                    conn.controlTransfer(0x41, 0x00, 0x0001, intf.id, null, 0, 300)
                    val baud = byteArrayOf(0x80.toByte(), 0x25, 0x00, 0x00)
                    conn.controlTransfer(0x41, 0x1E, 0, intf.id, baud, 4, 300)
                    conn.controlTransfer(0x41, 0x07, 0x0303, intf.id, null, 0, 300)
                }
                0x067B -> {
                    // PL2303 @ 9600 8N1
                    val lc = byteArrayOf(0x80.toByte(), 0x25, 0x00, 0x00, 0x00, 0x00, 0x08)
                    conn.controlTransfer(0x21, 0x20, 0, intf.id, lc, 7, 300)
                    conn.controlTransfer(0x21, 0x22, 0x03, intf.id, null, 0, 300)
                }
                0x0403 -> {
                    // FTDI @ 9600 8N1
                    conn.controlTransfer(0x40, 0x00, 0x0000, intf.id, null, 0, 300)
                    conn.controlTransfer(0x40, 0x03, 0x4138, intf.id, null, 0, 300)
                    conn.controlTransfer(0x40, 0x01, 0x0303, intf.id, null, 0, 300)
                }
                else -> {
                    // Standard CDC ACM 9600 8N1 + DTR/RTS
                    val lc = byteArrayOf(0x80.toByte(), 0x25, 0x00, 0x00, 0x00, 0x00, 0x08)
                    conn.controlTransfer(0x21, 0x20, 0, intf.id, lc, 7, 300)
                    conn.controlTransfer(0x21, 0x22, 0x03, intf.id, null, 0, 300)
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun sendUsbEscPos(usbManager: UsbManager, device: UsbDevice, bytes: ByteArray): Map<String, Any> {
        val epPair = findUsbBestInterface(device)
            ?: return mapOf("ok" to false, "error" to "USB device (${usbLabel(device)}) has no printer bulk-out endpoint")
        val intf = epPair.first
        val epOut = epPair.second
        val conn = usbManager.openDevice(device)
            ?: return mapOf("ok" to false, "error" to "Failed to open USB printer connection")
        return try {
            if (!conn.claimInterface(intf, true)) {
                return mapOf("ok" to false, "error" to "Could not claim USB printer interface")
            }
            initUsbSerialBridge(conn, device, intf)

            val chunkMax = minOf(maxOf(epOut.maxPacketSize, 64), 64)
            var offset = 0
            var zeroRetries = 0
            while (offset < bytes.size) {
                val len = minOf(chunkMax, bytes.size - offset)
                val slice = bytes.copyOfRange(offset, offset + len)
                val transferred = conn.bulkTransfer(epOut, slice, len, 5000)
                if (transferred < 0) {
                    return mapOf("ok" to false, "error" to "USB bulk transfer failed at byte $offset")
                }
                if (transferred == 0) {
                    zeroRetries += 1
                    if (zeroRetries > 25) {
                        return mapOf("ok" to false, "error" to "USB printer busy/timeout at byte $offset")
                    }
                    Thread.sleep(20)
                    continue
                }
                zeroRetries = 0
                offset += transferred
                if (offset < bytes.size) Thread.sleep(5)
            }
            Thread.sleep(200)
            mapOf(
                "ok" to true,
                "device" to usbLabel(device)
            )
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to "USB print error: ${e.message ?: "unknown"}")
        } finally {
            try {
                conn.releaseInterface(intf)
            } catch (_: Exception) {
            }
            conn.close()
        }
    }

    private fun sendTcpEscPos(host: String, port: Int, bytes: ByteArray): Map<String, Any> {
        return try {
            Socket().use { socket ->
                socket.connect(InetSocketAddress(host, port), 3000)
                val out = socket.getOutputStream()
                out.write(bytes)
                out.flush()
            }
            mapOf("ok" to true)
        } catch (e: Exception) {
            mapOf("ok" to false, "error" to (e.message ?: "Network printer unreachable"))
        }
    }

    private fun printHtmlReceipt(html: String, jobName: String, paperSize: String = "A5") {
        runOnUiThread {
            val isA4 = paperSize.equals("A4", ignoreCase = true)
            val webWidth = if (isA4) 960 else 580
            val webView = WebView(this)
            webView.settings.loadsImagesAutomatically = true
            webView.settings.allowContentAccess = true
            val widthSpec = android.view.View.MeasureSpec.makeMeasureSpec(webWidth, android.view.View.MeasureSpec.EXACTLY)
            val heightSpec = android.view.View.MeasureSpec.makeMeasureSpec(1800, android.view.View.MeasureSpec.AT_MOST)
            webView.measure(widthSpec, heightSpec)
            webView.layout(0, 0, webWidth, 1400)
            var printed = false
            webView.webViewClient = object : WebViewClient() {
                override fun onPageFinished(view: WebView, url: String?) {
                    if (printed) return
                    printed = true
                    view.measure(widthSpec, heightSpec)
                    view.layout(0, 0, webWidth, view.measuredHeight.coerceAtLeast(1000))
                    view.postDelayed({
                        val printManager =
                            getSystemService(Context.PRINT_SERVICE) as? PrintManager
                        if (printManager != null) {
                            val adapter = view.createPrintDocumentAdapter(jobName)
                            val mediaSize = if (isA4) {
                                PrintAttributes.MediaSize.ISO_A4
                            } else {
                                PrintAttributes.MediaSize.ISO_A5
                            }
                            val attrs = PrintAttributes.Builder()
                                .setMediaSize(mediaSize)
                                .setMinMargins(PrintAttributes.Margins.NO_MARGINS)
                                .build()
                            printManager.print(jobName, adapter, attrs)
                        }
                    }, 350L)
                }
            }
            activePrintWebView = webView
            webView.loadDataWithBaseURL(null, html, "text/html", "UTF-8", null)
        }
    }

    private fun saveFileToDownloads(filename: String, bytes: ByteArray, mimeType: String): String {
        val safeName = filename.replace(Regex("[^A-Za-z0-9._-]"), "_")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val resolver = applicationContext.contentResolver
            val values = ContentValues().apply {
                put(MediaStore.Downloads.DISPLAY_NAME, safeName)
                put(MediaStore.Downloads.MIME_TYPE, mimeType)
                put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
                put(MediaStore.Downloads.IS_PENDING, 1)
            }
            val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                ?: throw IOException("Could not create MediaStore entry for $safeName")
            resolver.openOutputStream(uri)?.use { out ->
                out.write(bytes)
                out.flush()
            } ?: throw IOException("Could not open output stream for $safeName")
            values.clear()
            values.put(MediaStore.Downloads.IS_PENDING, 0)
            resolver.update(uri, values, null, null)
            return "Downloaded to Downloads/$safeName"
        }
        @Suppress("DEPRECATION")
        val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
        if (!dir.exists()) dir.mkdirs()
        val file = File(dir, safeName)
        FileOutputStream(file).use { out ->
            out.write(bytes)
            out.flush()
        }
        return "Downloaded to ${file.absolutePath}"
    }

    private fun generateEBillPdfFile(
        billNumber: String,
        tokenNumber: String,
        dateStr: String,
        timeStr: String,
        restaurantName: String,
        restaurantTagline: String,
        restaurantAddress: String,
        restaurantPhone: String,
        restaurantGstin: String,
        restaurantFssai: String,
        restaurantFooter: String,
        paymentQrBase64: String,
        qrLabel: String = "SCAN TO PAY",
        upiId: String = "",
        tableName: String,
        orderType: String,
        customerName: String,
        items: List<Map<String, Any?>>,
        subtotal: Double,
        discount: Double,
        tax: Double,
        cgstPercent: Double,
        sgstPercent: Double,
        roundOff: Double = 0.0,
        total: Double,
        paymentStatus: String,
        paymentMode: String,
        payment: String
    ): File {
        val dir = File(cacheDir, "ebills")
        if (!dir.exists()) dir.mkdirs()
        val safeBill = billNumber.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val outFile = File(dir, "EBill_$safeBill.pdf")

        var qrBitmap: android.graphics.Bitmap? = null
        if (paymentQrBase64.isNotBlank()) {
            try {
                val decoded = android.util.Base64.decode(paymentQrBase64.trim(), android.util.Base64.DEFAULT)
                qrBitmap = android.graphics.BitmapFactory.decodeByteArray(decoded, 0, decoded.size)
            } catch (_: Exception) {
                qrBitmap = null
            }
        }

        val pageWidth = 420
        val lineHeight = 17
        val qrExtra = if (qrBitmap != null) 180 else 0
        val pageHeight = (410 + items.size * lineHeight + qrExtra).coerceAtLeast(480)
        val doc = PdfDocument()
        val pageInfo = PdfDocument.PageInfo.Builder(pageWidth, pageHeight, 1).create()
        val page = doc.startPage(pageInfo)
        val canvas = page.canvas

        val mono = Typeface.MONOSPACE
        val titlePaint = Paint().apply {
            color = Color.BLACK
            textSize = 18f
            typeface = Typeface.create(mono, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }
        val boldPaint = Paint().apply {
            color = Color.BLACK
            textSize = 11f
            typeface = Typeface.create(mono, Typeface.BOLD)
        }
        val bodyPaint = Paint().apply {
            color = Color.DKGRAY
            textSize = 11f
            typeface = mono
        }
        val rightPaint = Paint().apply {
            color = Color.BLACK
            textSize = 11f
            typeface = mono
            textAlign = Paint.Align.RIGHT
        }
        val dividerPaint = Paint().apply {
            color = Color.GRAY
            strokeWidth = 1f
            pathEffect = android.graphics.DashPathEffect(floatArrayOf(5f, 4f), 0f)
        }
        val solidLinePaint = Paint().apply {
            color = Color.BLACK
            strokeWidth = 1.8f
        }

        var y = 26f
        canvas.drawText(restaurantName.uppercase(), pageWidth / 2f, y, titlePaint)
        y += 14f
        bodyPaint.textAlign = Paint.Align.CENTER
        if (restaurantTagline.isNotBlank()) {
            boldPaint.textAlign = Paint.Align.CENTER
            boldPaint.textSize = 10f
            canvas.drawText(restaurantTagline.uppercase(), pageWidth / 2f, y, boldPaint)
            boldPaint.textAlign = Paint.Align.LEFT
            boldPaint.textSize = 11f
            y += 13f
        }
        if (restaurantAddress.isNotBlank()) {
            canvas.drawText(restaurantAddress, pageWidth / 2f, y, bodyPaint)
            y += 13f
        }
        if (restaurantPhone.isNotBlank()) {
            canvas.drawText("Ph: $restaurantPhone", pageWidth / 2f, y, bodyPaint)
            y += 13f
        }
        if (restaurantGstin.isNotBlank()) {
            boldPaint.textAlign = Paint.Align.CENTER
            canvas.drawText("GSTIN: $restaurantGstin", pageWidth / 2f, y, boldPaint)
            boldPaint.textAlign = Paint.Align.LEFT
            y += 13f
        }
        if (restaurantFssai.isNotBlank()) {
            boldPaint.textAlign = Paint.Align.CENTER
            canvas.drawText("FSSAI: $restaurantFssai", pageWidth / 2f, y, boldPaint)
            boldPaint.textAlign = Paint.Align.LEFT
            y += 13f
        }
        bodyPaint.textAlign = Paint.Align.LEFT
        y += 2f
        canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
        y += 13f

        fun drawMetaRow(label: String, value: String) {
            canvas.drawText(label, 20f, y, boldPaint)
            canvas.drawText(":", 145f, y, boldPaint)
            canvas.drawText(value, pageWidth - 20f, y, rightPaint)
            y += 14f
        }

        drawMetaRow("Bill No.", billNumber)
        if (dateStr.isNotBlank()) drawMetaRow("Date", dateStr)
        if (timeStr.isNotBlank()) drawMetaRow("Time", timeStr)
        drawMetaRow("Order Type", orderType)
        drawMetaRow("Table No.", tableName)
        if (tokenNumber.isNotBlank()) drawMetaRow("Token No.", "#$tokenNumber")

        canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
        y += 13f

        canvas.drawText("ITEM", 20f, y, boldPaint)
        canvas.drawText("QTY", 215f, y, boldPaint)
        rightPaint.typeface = Typeface.create(mono, Typeface.BOLD)
        canvas.drawText("UNIT", 310f, y, rightPaint)
        canvas.drawText("TOTAL", pageWidth - 20f, y, rightPaint)
        rightPaint.typeface = mono
        y += 7f
        canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
        y += 14f

        items.forEachIndexed { idx, it ->
            val name = "${idx + 1}. ${(it["name"] ?: "").toString()}"
            val qty = (it["qty"] as? Number)?.toInt() ?: 1
            val amt = (it["total"] as? Number)?.toDouble() ?: 0.0
            val unit = (it["unitPrice"] as? Number)?.toDouble() ?: (if (qty > 0) amt / qty else amt)
            val clipped = if (name.length > 23) name.substring(0, 22) + "…" else name
            canvas.drawText(clipped, 20f, y, boldPaint)
            canvas.drawText("$qty", 222f, y, bodyPaint)
            canvas.drawText("₹${String.format(Locale.US, "%.2f", unit)}", 310f, y, rightPaint)
            rightPaint.typeface = Typeface.create(mono, Typeface.BOLD)
            canvas.drawText("₹${String.format(Locale.US, "%.2f", amt)}", pageWidth - 20f, y, rightPaint)
            rightPaint.typeface = mono
            y += lineHeight.toFloat()
        }

        canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
        y += 13f
        canvas.drawText("SUBTOTAL", 20f, y, bodyPaint)
        canvas.drawText("₹${String.format(Locale.US, "%.2f", subtotal)}", pageWidth - 20f, y, rightPaint)
        y += 14f
        if (discount > 0) {
            canvas.drawText("DISCOUNT", 20f, y, bodyPaint)
            canvas.drawText("-₹${String.format(Locale.US, "%.2f", discount)}", pageWidth - 20f, y, rightPaint)
            y += 14f
        }
        val totalPct = cgstPercent + sgstPercent
        val cgstAmt = if (totalPct > 0) tax * (cgstPercent / totalPct) else tax / 2.0
        val sgstAmt = tax - cgstAmt
        canvas.drawText("CGST (${String.format(Locale.US, "%.1f", cgstPercent)}%)", 20f, y, bodyPaint)
        canvas.drawText("₹${String.format(Locale.US, "%.2f", cgstAmt)}", pageWidth - 20f, y, rightPaint)
        y += 14f
        canvas.drawText("SGST (${String.format(Locale.US, "%.1f", sgstPercent)}%)", 20f, y, bodyPaint)
        canvas.drawText("₹${String.format(Locale.US, "%.2f", sgstAmt)}", pageWidth - 20f, y, rightPaint)
        y += 14f
        val roSign = if (roundOff >= 0) "+" else "-"
        canvas.drawText("ROUND OFF", 20f, y, bodyPaint)
        canvas.drawText("$roSign₹${String.format(Locale.US, "%.2f", kotlin.math.abs(roundOff))}", pageWidth - 20f, y, rightPaint)
        y += 10f

        canvas.drawLine(20f, y, pageWidth - 20f, y, solidLinePaint)
        y += 17f
        titlePaint.textAlign = Paint.Align.LEFT
        titlePaint.textSize = 14f
        canvas.drawText("GRAND TOTAL", 20f, y, titlePaint)
        rightPaint.typeface = Typeface.create(mono, Typeface.BOLD)
        rightPaint.textSize = 15f
        canvas.drawText("₹${String.format(Locale.US, "%.2f", total)}", pageWidth - 20f, y, rightPaint)
        rightPaint.typeface = mono
        rightPaint.textSize = 11f
        y += 8f
        canvas.drawLine(20f, y, pageWidth - 20f, y, solidLinePaint)
        y += 13f

        if (customerName.isNotBlank()) {
            drawMetaRow("Customer Name", customerName)
            canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
            y += 13f
        }

        val pStatus = if (paymentStatus.isNotBlank()) paymentStatus else payment
        val pMode = if (paymentMode.isNotBlank()) paymentMode else payment
        canvas.drawText("Payment Status", 20f, y, bodyPaint)
        rightPaint.typeface = Typeface.create(mono, Typeface.BOLD)
        canvas.drawText(pStatus.uppercase(), pageWidth - 20f, y, rightPaint)
        y += 14f
        canvas.drawText("Payment Mode", 20f, y, bodyPaint)
        canvas.drawText(pMode.uppercase(), pageWidth - 20f, y, rightPaint)
        rightPaint.typeface = mono
        y += 16f

        boldPaint.textAlign = Paint.Align.CENTER
        canvas.drawText(
            if (restaurantFooter.isNotBlank()) restaurantFooter.uppercase() else "THANK YOU, VISIT AGAIN!",
            pageWidth / 2f,
            y,
            boldPaint
        )
        y += 13f
        bodyPaint.textAlign = Paint.Align.CENTER
        canvas.drawText("─── ★ ───", pageWidth / 2f, y, bodyPaint)
        y += 13f
        canvas.drawText("THANK YOU • Visit Again!", pageWidth / 2f, y, boldPaint)

        if (qrBitmap != null) {
            y += 8f
            canvas.drawLine(20f, y, pageWidth - 20f, y, dividerPaint)
            y += 13f
            canvas.drawText(qrLabel, pageWidth / 2f, y, boldPaint)
            y += 6f
            val qrSize = 126f
            val left = (pageWidth - qrSize) / 2f
            val destRect = android.graphics.RectF(left, y, left + qrSize, y + qrSize)
            canvas.drawBitmap(qrBitmap, null, destRect, null)
            qrBitmap.recycle()
            if (upiId.isNotBlank()) {
                y += qrSize + 12f
                bodyPaint.textAlign = Paint.Align.CENTER
                canvas.drawText("UPI: $upiId", pageWidth / 2f, y, bodyPaint)
            }
        }

        boldPaint.textAlign = Paint.Align.LEFT
        bodyPaint.textAlign = Paint.Align.LEFT

        doc.finishPage(page)
        FileOutputStream(outFile).use { out ->
            doc.writeTo(out)
        }
        doc.close()
        return outFile
    }

    override fun onDestroy() {
        stopOngoingBtScan()
        closeCachedBtSocket()
        unregisterUsbReceiver()
        tts?.stop()
        tts?.shutdown()
        printExecutor.shutdownNow()
        super.onDestroy()
    }
}
