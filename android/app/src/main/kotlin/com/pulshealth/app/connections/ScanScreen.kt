package com.pulshealth.app.connections

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.provider.Settings
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts.RequestPermission
import androidx.camera.core.CameraSelector
import androidx.camera.core.ImageProxy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.view.LifecycleCameraController
import androidx.camera.view.PreviewView
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.net.toUri
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.pulshealth.app.PulsHealthApp
import com.pulshealth.app.R
import com.pulshealth.app.ui.MainButton
import com.pulshealth.app.ui.Screen
import com.pulshealth.core.qr.GreyImage
import com.pulshealth.core.qr.QrReader
import java.util.concurrent.Executors

private fun Context.mayUseCamera() = checkSelfPermission(Manifest.permission.CAMERA) == PackageManager.PERMISSION_GRANTED

/** Whether to offer scanning at all: some tablets have no camera. */
fun Context.hasCamera() = packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_ANY)

/**
 * Reads any PulsHealth code and hands it on like a pasted link: the page it opens
 * shows what it is, and nothing is sent before the person agrees there. No
 * picture is kept.
 */
@Composable
fun ScanScreen(app: PulsHealthApp, form: ConnectForm, onBack: () -> Unit, onLink: (String) -> Unit) {
    val context = LocalContext.current
    var allowed by remember { mutableStateOf(context.mayUseCamera()) }
    var asked by rememberSaveable { mutableStateOf(false) }
    val ask = rememberLauncherForActivityResult(RequestPermission()) { allowed = it }
    LaunchedEffect(Unit) {
        if (!allowed && !asked) {
            asked = true
            ask.launch(Manifest.permission.CAMERA)
        }
    }
    // It may have been allowed in Android's settings meanwhile.
    LifecycleResumeEffect(Unit) {
        allowed = context.mayUseCamera()
        onPauseOrDispose {}
    }

    var problem by remember { mutableStateOf<Int?>(null) }
    var done by remember { mutableStateOf(false) }
    if (allowed) {
        ScanPage(problem, onBack) {
            Camera(
                onCode = {
                    if (!done) {
                        val page = form.open(app, it)
                        if (page != null) {
                            done = true
                            onLink(page)
                        } else {
                            problem = form.error.takeIf { it != R.string.connect_nothing } ?: R.string.scan_not_ours
                            form.forgetError()
                        }
                    }
                },
                onFailure = { problem = R.string.scan_no_camera },
            )
        }
    } else {
        CameraIsOff(onBack) {
            context.startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, "package:${context.packageName}".toUri())
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
        }
    }
}

@Composable
internal fun CameraIsOff(onBack: () -> Unit, onSettings: () -> Unit) = Screen(stringResource(R.string.scan_title), onBack) {
    Text(stringResource(R.string.scan_off))
    MainButton(stringResource(R.string.scan_settings), onSettings)
}

/** What the camera sees over the whole screen, light or dark. */
@Composable
internal fun ScanPage(problem: Int?, onBack: () -> Unit, camera: @Composable () -> Unit) = Box(
    Modifier.fillMaxSize().background(Color.Black),
) {
    camera()
    Box(Modifier.fillMaxSize().safeDrawingPadding()) {
        IconButton(onBack, Modifier.padding(4.dp).background(Color.Black.copy(alpha = 0.55f), RoundedCornerShape(50))) {
            Icon(painterResource(R.drawable.ic_close), stringResource(R.string.back), tint = Color.White)
        }
        Box(Modifier.align(Alignment.Center).size(240.dp).border(3.dp, Color.White, RoundedCornerShape(24.dp)))
        Text(
            stringResource(problem ?: R.string.scan_point),
            Modifier.align(Alignment.BottomCenter).padding(24.dp)
                .background(if (problem != null) Color(0xFFB3261E) else Color.Black.copy(alpha = 0.55f), RoundedCornerShape(12.dp))
                .padding(16.dp).semantics { liveRegion = LiveRegionMode.Polite },
            color = Color.White,
            textAlign = TextAlign.Center,
        )
    }
}

@Composable
private fun Camera(onCode: (String) -> Unit, onFailure: () -> Unit) {
    val context = LocalContext.current
    val owner = LocalLifecycleOwner.current
    val found by rememberUpdatedState(onCode)
    val failed by rememberUpdatedState(onFailure)
    val controller = remember { LifecycleCameraController(context) }
    DisposableEffect(owner) {
        val reader = Executors.newSingleThreadExecutor()
        val main = context.mainExecutor
        controller.imageAnalysisResolutionSelector = ResolutionSelector.Builder()
            .setResolutionStrategy(ResolutionStrategy(android.util.Size(1280, 960), ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER))
            .build()
        controller.setEnabledUseCases(LifecycleCameraController.IMAGE_ANALYSIS)
        controller.setImageAnalysisAnalyzer(reader) { image ->
            image.use { read(it) }?.let { code -> main.execute { found(code) } }
        }
        controller.initializationFuture.addListener({
            // A laptop or a tablet may only have the one that faces the person.
            val camera = listOf(CameraSelector.DEFAULT_BACK_CAMERA, CameraSelector.DEFAULT_FRONT_CAMERA)
                .firstOrNull { runCatching { controller.hasCamera(it) }.getOrDefault(false) }
            if (camera == null) {
                failed()
            } else {
                controller.cameraSelector = camera
                controller.bindToLifecycle(owner)
            }
        }, main)
        onDispose {
            controller.unbind()
            reader.shutdown()
        }
    }
    AndroidView({ PreviewView(it).apply { this.controller = controller } }, Modifier.fillMaxSize())
}

/** The first plane of a camera's picture is its brightness, which is all that a code needs. */
private fun read(image: ImageProxy): String? {
    val plane = image.planes[0]
    val bytes = ByteArray(plane.buffer.remaining()).also(plane.buffer::get)
    return QrReader.read(GreyImage(image.width, image.height, bytes, plane.rowStride))
}
