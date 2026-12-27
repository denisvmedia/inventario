package uk.vojt.denis.inventario

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Settings
import android.view.WindowManager
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.camera.compose.CameraXViewfinder
import androidx.camera.core.*
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.lifecycle.awaitInstance
import androidx.camera.viewfinder.compose.MutableCoordinateTransformer
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleOut
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.gestures.detectTransformGestures
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.paneTitle
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.round
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.google.zxing.BinaryBitmap
import com.google.zxing.PlanarYUVLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.File
import java.util.concurrent.Executors
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.coroutines.suspendCoroutine

/** What the photos are for; it decides the hints and what happens at the end. */
internal enum class CameraPurpose { NewItem, Attach, Label }

/** One bound camera: the preview, the shutter and the label reader. */
private class CameraSession(private val context: Context) {
    var surface by mutableStateOf<SurfaceRequest?>(null)
        private set
    var camera by mutableStateOf<Camera?>(null)
        private set
    var failed by mutableStateOf(false)
        private set
    private val shape = ResolutionSelector.Builder().setAspectRatioStrategy(AspectRatioStrategy.RATIO_4_3_FALLBACK_AUTO_STRATEGY).build()
    private val preview = Preview.Builder().setResolutionSelector(shape).build().apply { setSurfaceProvider { surface = it } }
    private val capture = ImageCapture.Builder().setResolutionSelector(shape)
        .setCaptureMode(ImageCapture.CAPTURE_MODE_MINIMIZE_LATENCY).build()
    private val analysis = ImageAnalysis.Builder().setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST).build()
    private val worker = Executors.newSingleThreadExecutor()

    suspend fun run(owner: androidx.lifecycle.LifecycleOwner, code: (String) -> Unit) {
        val main = ContextCompat.getMainExecutor(context)
        val reader = QRCodeReader()
        analysis.setAnalyzer(worker) { frame ->
            frame.use { reader.read(it) }?.let { text -> main.execute { code(text) } }
        }
        val provider = try { ProcessCameraProvider.awaitInstance(context) } catch (_: Exception) { failed = true; return }
        try {
            val lens = listOf(CameraSelector.DEFAULT_BACK_CAMERA, CameraSelector.DEFAULT_FRONT_CAMERA).firstOrNull(provider::hasCamera)
            if (lens == null) { failed = true; return }
            camera = provider.bindToLifecycle(owner, lens, preview, capture, analysis)
            awaitCancellation()
        } catch (_: IllegalArgumentException) {
            failed = true
        } catch (_: IllegalStateException) {
            failed = true
        } finally {
            provider.unbind(preview, capture, analysis)
            analysis.clearAnalyzer()
            worker.shutdown()
        }
    }

    suspend fun shoot(target: File, rotation: Int): Unit = suspendCoroutine { result ->
        capture.targetRotation = rotation
        capture.takePicture(ImageCapture.OutputFileOptions.Builder(target).build(), ContextCompat.getMainExecutor(context),
            object : ImageCapture.OnImageSavedCallback {
                override fun onImageSaved(output: ImageCapture.OutputFileResults) = result.resume(Unit)
                override fun onError(error: ImageCaptureException) = result.resumeWithException(AppError(Failure.Camera))
            })
    }

    private fun QRCodeReader.read(frame: ImageProxy): String? {
        val plane = frame.planes[0]
        val bytes = ByteArray(plane.buffer.remaining()).also(plane.buffer::get)
        val source = PlanarYUVLuminanceSource(bytes, plane.rowStride, frame.height, 0, 0, frame.width, frame.height, false)
        return try { decode(BinaryBitmap(HybridBinarizer(source))).text } catch (_: Exception) { null } finally { reset() }
    }
}

@Composable
internal fun CameraScreen(
    purpose: CameraPurpose, scopeName: String, limit: Int, isLabel: (String) -> Boolean, close: () -> Unit,
    openLabel: (String) -> Unit, done: (List<StagedFile>) -> Unit, byHand: (() -> Unit)?,
) {
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED) }
    var asked by rememberSaveable { mutableStateOf(false) }
    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { allowed = it; asked = true }
    LaunchedEffect(Unit) { if (!allowed && !asked) permission.launch(Manifest.permission.CAMERA) }
    androidx.lifecycle.compose.LifecycleResumeEffect(Unit) {
        allowed = ContextCompat.checkSelfPermission(context, Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED
        onPauseOrDispose {}
    }
    val scope = rememberCoroutineScope()
    val haptics = LocalHapticFeedback.current
    var label by rememberSaveable { mutableStateOf(purpose == CameraPurpose.Label) }
    val shots = remember { mutableStateListOf<StagedFile>() }
    var found by remember { mutableStateOf<String?>(null) }
    var busy by remember { mutableStateOf(false) }
    var flash by remember { mutableStateOf(false) }
    var torch by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<Failure?>(null) }
    val session = remember { CameraSession(context) }
    val owner = LocalLifecycleOwner.current
    val labelMode by rememberUpdatedState(label)
    LightStatusBarIcons(onPicture = true, full = true)
    LaunchedEffect(allowed) {
        if (allowed) session.run(owner) { text ->
            if (found != text && isLabel(text)) {
                haptics.performHapticFeedback(HapticFeedbackType.Confirm)
                found = text
                if (labelMode) openLabel(text)
            } else if (labelMode && !isLabel(text)) problem = Failure.Label
        }
    }
    LaunchedEffect(problem) { if (problem != null) { delay(3500); problem = null } }
    LaunchedEffect(found) { if (found != null) { delay(6000); found = null } }
    fun leave() {
        shots.forEach { it.file.delete() }
        close()
    }
    var leaving by remember { mutableStateOf(false) }
    fun ask() { if (shots.isEmpty()) leave() else leaving = true }
    androidx.activity.compose.BackHandler(onBack = ::ask)
    if (leaving) ConfirmInventoryAction(R.string.delete, pluralStringResource(R.plurals.discard_photos, shots.size, shots.size), false, null,
        { leaving = false }, ::leave)
    fun stage(uris: List<Uri>, photos: Boolean) {
        if (uris.isEmpty()) return
        busy = true
        scope.launch {
            try {
                if (label) attempt({ problem = it }) { openLabel(readQr(context, scopeName, uris.first())) }
                else {
                    var refused: Failure? = null
                    shots += stageFiles(context, scopeName, uris, photos) { refused = it }
                    // The text about a refused file is on this screen, so it stays open then.
                    if (refused == null) done(shots.toList()) else problem = refused
                }
            } finally { busy = false }
        }
    }
    val gallery = rememberLauncherForActivityResult(ActivityResultContracts.PickMultipleVisualMedia(maxOf(2, limit))) { stage(it, true) }
    val single = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { stage(listOfNotNull(it), true) }
    val documents = rememberLauncherForActivityResult(ActivityResultContracts.OpenMultipleDocuments()) { stage(it, false) }
    val view = LocalView.current
    fun shoot() {
        if (busy || shots.size >= limit) return
        busy = true
        haptics.performHapticFeedback(HapticFeedbackType.ContextClick)
        scope.launch {
            val file = File.createTempFile("photo-", ".jpg", captureDirectory(context, scopeName))
            try {
                attempt({ file.delete(); problem = it }) {
                    session.shoot(file, view.display?.rotation ?: 0)
                    flash = true
                    shots += StagedFile(file, defaultPhotoName(context, "image/jpeg"), "image/jpeg")
                }
            } finally { busy = false }
        }
    }
    LaunchedEffect(flash) { if (flash) { delay(90); flash = false } }

    val title = stringResource(R.string.scan_item)
    // The page under the camera gets no touches, and a screen reader does not find it.
    Box(Modifier.fillMaxSize().background(Color.Black).pointerInput(Unit) {}.semantics { paneTitle = title }.testTag("camera")) {
        if (allowed && !session.failed) Viewfinder(session, label)
        else CameraOff(session.failed, asked) {
            if (asked && !(context as Activity).shouldShowRequestPermissionRationale(Manifest.permission.CAMERA)) context.startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", context.packageName, null)))
            else permission.launch(Manifest.permission.CAMERA)
        }
        AnimatedVisibility(flash, enter = fadeIn(), exit = fadeOut()) { Box(Modifier.fillMaxSize().background(Color.White.copy(alpha = 0.7f))) }

        Row(Modifier.fillMaxWidth().windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Top)).padding(8.dp),
            verticalAlignment = Alignment.CenterVertically) {
            RoundButton(Glyph.Close, R.string.close, ::ask)
            Text(
                stringResource(when {
                    label -> R.string.camera_label_hint
                    purpose == CameraPurpose.NewItem -> R.string.camera_item_hint
                    else -> R.string.camera_photo_hint
                }),
                Modifier.weight(1f).padding(horizontal = 8.dp), color = Color.White, textAlign = TextAlign.Center,
                style = MaterialTheme.typography.titleSmall.copy(shadow = Shadow(Color.Black, blurRadius = 8f)),
            )
            if (session.camera?.cameraInfo?.hasFlashUnit() == true) RoundButton(
                if (torch) Glyph.FlashOn else Glyph.FlashOff, if (torch) R.string.light_off else R.string.light_on) {
                torch = !torch
                session.camera?.cameraControl?.enableTorch(torch)
            } else Spacer(Modifier.size(48.dp))
        }

        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth()
            .background(Brush.verticalGradient(listOf(Color.Transparent, Color.Black.copy(alpha = 0.75f))))
            .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom)).padding(top = 32.dp, bottom = 12.dp),
            horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(16.dp)) {
            val link = found
            if (link != null && !label && shots.isEmpty()) Button(onClick = { openLabel(link) }) {
                GlyphIcon(Glyph.Scan, Modifier.size(20.dp))
                Spacer(Modifier.width(8.dp))
                Text(stringResource(R.string.open_found_label))
            }
            problem?.let {
                Surface(shape = CircleShape, color = MaterialTheme.colorScheme.errorContainer) {
                    Text(stringResource(it.message()), Modifier.padding(horizontal = 16.dp, vertical = 8.dp), textAlign = TextAlign.Center,
                        style = MaterialTheme.typography.bodyMedium)
                }
            }
            if (shots.isNotEmpty()) Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                shots.toList().forEach { shot -> Shot(shot) { shots.remove(shot); shot.file.delete() } }
            }
            Row(Modifier.fillMaxWidth().padding(horizontal = 24.dp), verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.SpaceBetween) {
                Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    RoundButton(Glyph.Gallery, R.string.pick_photo) {
                        val request = PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)
                        if (label || limit - shots.size < 2) single.launch(request) else gallery.launch(request)
                    }
                    if (!label) RoundButton(Glyph.Document, R.string.pick_document) {
                        documents.launch(if (purpose == CameraPurpose.NewItem) arrayOf("application/pdf", "image/*") else arrayOf("*/*"))
                    }
                }
                if (label) Spacer(Modifier.size(76.dp)) else Shutter(enabled = session.camera != null && !busy && shots.size < limit, ::shoot)
                Box(Modifier.weight(1f), contentAlignment = Alignment.CenterEnd) {
                    when {
                        busy -> CircularProgressIndicator(Modifier.size(28.dp), color = Color.White, strokeWidth = 3.dp)
                        shots.isNotEmpty() -> Button(onClick = { done(shots.toList()) }, contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp)) {
                            Text(pluralStringResource(R.plurals.use_photos, shots.size, shots.size), textAlign = TextAlign.Center, maxLines = 2)
                        }
                        byHand != null && !label -> TextButton(onClick = byHand, colors = ButtonDefaults.textButtonColors(contentColor = Color.White)) {
                            Text(stringResource(R.string.by_hand), textAlign = TextAlign.Center)
                        }
                    }
                }
            }
            if (purpose == CameraPurpose.NewItem) Row(
                Modifier.background(Color.White.copy(alpha = 0.16f), CircleShape).padding(4.dp),
            ) {
                listOf(false to R.string.camera_item, true to R.string.camera_label).forEach { (mode, name) ->
                    val on = mode == label
                    Text(stringResource(name), Modifier.clip(CircleShape).background(if (on) Color.White else Color.Transparent)
                        .clickable(role = Role.Tab) {
                            haptics.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            label = mode
                            found = null
                        }.padding(horizontal = 20.dp, vertical = 10.dp),
                        color = if (on) Color.Black else Color.White, style = MaterialTheme.typography.labelLarge)
                }
            }
        }
    }
}

@Composable
private fun Viewfinder(session: CameraSession, label: Boolean) {
    val request = session.surface ?: return
    val transformer = remember { MutableCoordinateTransformer() }
    var focus by remember { mutableStateOf<Offset?>(null) }
    LaunchedEffect(focus) { if (focus != null) { delay(900); focus = null } }
    Box(Modifier.fillMaxSize()) {
        CameraXViewfinder(
            request, Modifier.fillMaxSize()
                .pointerInput(session.camera) {
                    detectTapGestures { tap ->
                        val point = with(transformer) { tap.transform() }
                        val factory = SurfaceOrientedMeteringPointFactory(request.resolution.width.toFloat(), request.resolution.height.toFloat())
                        session.camera?.cameraControl?.startFocusAndMetering(
                            FocusMeteringAction.Builder(factory.createPoint(point.x, point.y)).build())
                        focus = tap
                    }
                }
                .pointerInput(session.camera) {
                    detectTransformGestures { _, _, zoom, _ ->
                        val state = session.camera?.cameraInfo?.zoomState?.value ?: return@detectTransformGestures
                        session.camera?.cameraControl?.setZoomRatio((state.zoomRatio * zoom).coerceIn(state.minZoomRatio, state.maxZoomRatio))
                    }
                },
            coordinateTransformer = transformer,
        )
        AimingFrame(label)
        AnimatedVisibility(focus != null, exit = fadeOut() + scaleOut(), modifier = Modifier.offset {
            (focus ?: Offset.Zero).round() - androidx.compose.ui.unit.IntOffset(36.dp.roundToPx(), 36.dp.roundToPx())
        }) { Box(Modifier.size(72.dp).border(2.dp, Color.White, CircleShape)) }
    }
}

/** Corner marks that show where to hold the item, or a square for a label. */
@Composable
private fun AimingFrame(label: Boolean) {
    val shape by animateFloatAsState(if (label) 1f else 1.12f, label = "frame")
    Canvas(Modifier.fillMaxSize()) {
        // In a low window, such as a phone on its side, the frame fits between the hint above it and the buttons below it.
        val low = size.height < 480.dp.toPx()
        val width = if (low) (size.height * if (label) 0.38f else 0.7f).coerceAtMost(size.width * 0.82f)
        else (size.minDimension * if (label) 0.62f else 0.82f).coerceAtMost(520.dp.toPx())
        val height = if (low) size.height * 0.38f else width * shape
        val left = (size.width - width) / 2
        val top = if (low) size.height * 0.22f else (size.height - height) / 2 - size.height * 0.05f
        val arm = 34.dp.toPx()
        val radius = 22.dp.toPx()
        val path = Path().apply {
            addRoundRect(androidx.compose.ui.geometry.RoundRect(left, top, left + width, top + height, CornerRadius(radius)))
        }
        clipRect(left - 9, top - 9, left + arm, top + arm) { drawPath(path, Color.White, style = Stroke(4.dp.toPx())) }
        clipRect(left + width - arm, top - 9, left + width + 9, top + arm) { drawPath(path, Color.White, style = Stroke(4.dp.toPx())) }
        clipRect(left - 9, top + height - arm, left + arm, top + height + 9) { drawPath(path, Color.White, style = Stroke(4.dp.toPx())) }
        clipRect(left + width - arm, top + height - arm, left + width + 9, top + height + 9) {
            drawPath(path, Color.White, style = Stroke(4.dp.toPx()))
        }
    }
}

@Composable
private fun RoundButton(glyph: Glyph, label: Int, click: () -> Unit) = IconButton(
    onClick = click, colors = IconButtonDefaults.iconButtonColors(containerColor = Color.Black.copy(alpha = 0.4f), contentColor = Color.White),
) { GlyphIcon(glyph, description = stringResource(label)) }

@Composable
private fun Shutter(enabled: Boolean, shoot: () -> Unit) {
    val name = stringResource(R.string.take_photo)
    Box(Modifier.size(76.dp).border(4.dp, Color.White.copy(alpha = if (enabled) 1f else 0.4f), CircleShape).padding(8.dp).clip(CircleShape)
        .background(Color.White.copy(alpha = if (enabled) 1f else 0.4f)).clickable(enabled = enabled, onClick = shoot)
        .semantics { contentDescription = name; role = Role.Button })
}

@Composable
internal fun Shot(shot: StagedFile, size: androidx.compose.ui.unit.Dp = 60.dp, remove: (() -> Unit)?) {
    val photo by produceState<android.graphics.Bitmap?>(null, shot.file.path) {
        if (shot.isPhoto) value = withContext(Dispatchers.IO) { decodePhoto(shot.file, 480) }
    }
    Box(Modifier.size(size)) {
        val image = photo
        if (image != null) Image(image.asImageBitmap(), shot.title, Modifier.fillMaxSize().clip(RoundedCornerShape(12.dp)),
            contentScale = ContentScale.Crop)
        else GlyphTile(if (shot.isPhoto) Glyph.Photo else Glyph.Document, size, size / 2)
        if (remove != null) Box(Modifier.align(Alignment.TopEnd).size(40.dp).clickable(onClick = remove), contentAlignment = Alignment.TopEnd) {
            Surface(Modifier.padding(4.dp).size(24.dp), shape = CircleShape, color = Color.Black.copy(alpha = 0.65f), contentColor = Color.White) {
                GlyphIcon(Glyph.Close, Modifier.padding(4.dp), stringResource(R.string.remove_file))
            }
        }
    }
}

@Composable
private fun CameraOff(missing: Boolean, asked: Boolean, allow: () -> Unit) {
    Column(Modifier.fillMaxSize().padding(32.dp).padding(bottom = 160.dp), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(16.dp, Alignment.CenterVertically)) {
        if (!missing && !asked) return@Column
        GlyphTile(Glyph.Camera, 72.dp, 36.dp)
        Text(stringResource(if (missing) R.string.error_camera else R.string.camera_denied), color = Color.White,
            textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyLarge)
        if (!missing) Button(onClick = allow) { Text(stringResource(R.string.allow_camera)) }
    }
}
