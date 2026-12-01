package com.genesis.app.explore

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CheckboxDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import com.genesis.app.R
import com.genesis.core.design.LocalReaderColors
import com.genesis.core.domain.study.PlaceCertainty
import com.genesis.core.domain.study.PlaceSummary
import com.genesis.core.domain.study.Route
import com.google.android.gms.maps.CameraUpdateFactory
import com.google.android.gms.maps.model.MapStyleOptions
import com.google.android.gms.maps.model.CameraPosition
import com.google.android.gms.maps.model.Dash
import com.google.android.gms.maps.model.Gap
import com.google.android.gms.maps.model.JointType
import com.google.android.gms.maps.model.LatLng
import com.google.android.gms.maps.model.LatLngBounds
import com.google.android.gms.maps.model.RoundCap
import com.google.maps.android.compose.GoogleMap
import com.google.maps.android.compose.MapProperties
import com.google.maps.android.compose.MapUiSettings
import com.google.maps.android.compose.Marker
import com.google.maps.android.compose.MarkerState
import com.google.maps.android.compose.Polyline
import com.google.maps.android.compose.rememberCameraPositionState
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlin.math.roundToInt

/** Egypt to Mesopotamia, Israel in the middle (BibleMapView.biblicalWorld on iOS). */
private val biblicalWorld = LatLngBounds(LatLng(26.0, 27.5), LatLng(38.0, 43.5))
private val biblicalCenter = CameraPosition.fromLatLngZoom(LatLng(32.0, 35.5), 5f)

/**
 * Bible places on a map, with Paul's journeys and a traditional Exodus route
 * (BibleMapView on iOS; Premium's historical content). Markers are tinted by
 * how certain the location is, and an uncertain place's title says so, so the
 * difference never rests on colour alone. A place opens its page.
 */
@Composable
internal fun BibleMap(context: ExploreContext) {
    val study = context.study ?: return
    val colors = LocalReaderColors.current
    val loaded by produceState<Pair<List<PlaceSummary>, List<Route>>?>(null, study) {
        // The best-attested places keep the map readable and quick to draw; all of them are in search.
        value = withContext(Dispatchers.IO) { runCatching { study.mappedPlaces(minimumMentions = 4, limit = 250) to study.routes() }.getOrNull() }
    }
    var routeId by rememberSaveable { mutableStateOf<String?>(null) }
    var showsUncertain by rememberSaveable { mutableStateOf(true) }
    var selected by rememberSaveable { mutableStateOf<Int?>(null) }
    var showsKey by remember { mutableStateOf(false) }
    val (places, routes) = loaded ?: (emptyList<PlaceSummary>() to emptyList())
    val route = routes.firstOrNull { it.id == routeId }
    val camera = rememberCameraPositionState { position = biblicalCenter }

    // A journey frames its whole line; All Places returns to the biblical world.
    LaunchedEffect(route, loaded != null) {
        if (loaded == null) return@LaunchedEffect
        val points = route?.let(::line).orEmpty()
        runCatching {
            if (points.size >= 2) {
                val bounds = LatLngBounds.builder().apply { points.forEach(::include) }.build()
                camera.animate(CameraUpdateFactory.newLatLngBounds(bounds, 120))
            } else {
                camera.animate(CameraUpdateFactory.newLatLngBounds(biblicalWorld, 40))
            }
        }
    }

    val shownPlaces = route?.stops ?: if (showsUncertain) places else places.filter { it.certainty != PlaceCertainty.UNCERTAIN }
    val accent = colors.accent
    val keyLabel = stringResource(R.string.map_key_label)
    val density = LocalDensity.current.density
    val pins = remember(density) { PinIcons(density) }
    // Balloons where they fit at this zoom, dots elsewhere (as MapKit collapses crowded markers).
    val zoomStep by remember { derivedStateOf { (camera.position.zoom * 4).roundToInt() / 4f } }
    val balloons = remember(shownPlaces, zoomStep) { balloonPlaces(shownPlaces, zoomStep) }
    Box(Modifier.fillMaxSize()) {
        GoogleMap(
            modifier = Modifier.fillMaxSize(),
            cameraPositionState = camera,
            properties = MapProperties(isBuildingEnabled = false, mapStyleOptions = noPlacesOfInterest),
            uiSettings = MapUiSettings(mapToolbarEnabled = false, zoomControlsEnabled = false, compassEnabled = true),
            onMapClick = { selected = null },
        ) {
            route?.let { shown ->
                Polyline(
                    points = line(shown),
                    color = accent,
                    width = 9f,
                    pattern = listOf(Dash(24f), Gap(15f)),
                    jointType = JointType.ROUND,
                    startCap = RoundCap(),
                    endCap = RoundCap(),
                )
            }
            shownPlaces.forEachIndexed { index, place ->
                val latitude = place.latitude ?: return@forEachIndexed
                val longitude = place.longitude ?: return@forEachIndexed
                val uncertain = place.certainty == PlaceCertainty.UNCERTAIN
                val color = tint(place.certainty, accent, colors.secondaryText).toArgb()
                val isSelected = selected == place.id
                val isDot = route == null && !isSelected && place.id !in balloons
                val icon = when {
                    route != null -> pins.balloon(PinMark.Number(index + 1), color, isSelected)
                    isDot -> pins.dot(color)
                    else -> pins.balloon(PinMark.Glyph(place.pinGlyph), color, isSelected)
                }
                Marker(
                    state = remember(place.id, routeId) { MarkerState(LatLng(latitude, longitude)) },
                    title = (if (route != null) "${index + 1}. " else "") + place.name + if (uncertain) " (?)" else "",
                    icon = icon,
                    anchor = if (isDot) Offset(0.5f, 0.5f) else Offset(0.5f, 1f),
                    zIndex = if (isSelected) 2f else if (isDot) 0f else 1f,
                    onClick = {
                        selected = place.id
                        true
                    },
                )
            }
        }

        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                JourneyMenu(routes, route, showsUncertain, onRoute = { routeId = it; selected = null }, onUncertain = { showsUncertain = it })
                Text(
                    "i",
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    color = colors.text,
                    modifier = Modifier.size(36.dp).shadow(2.dp, CircleShape).clip(CircleShape).background(colors.surface)
                        .clickable { showsKey = true }.padding(top = 6.dp)
                        .semantics { contentDescription = keyLabel },
                    textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                )
                Box(Modifier.weight(1f))
                route?.let { shown ->
                    Pill(shown.passage) { context.onRead(shown.firstVerse) }
                }
            }
        }

        val place = selected?.let { id -> shownPlaces.firstOrNull { it.id == id } }
        if (place != null) {
            Row(
                Modifier.align(Alignment.BottomCenter).padding(16.dp).fillMaxWidth()
                    .shadow(4.dp, RoundedCornerShape(20.dp)).clip(RoundedCornerShape(20.dp)).background(colors.surface).padding(14.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(place.name, style = MaterialTheme.typography.titleMedium, color = colors.text)
                    Text(
                        if (place.verseCount == 1) stringResource(R.string.map_one_mention, kindTitle(place.kind))
                        else stringResource(R.string.map_mentions, kindTitle(place.kind), place.verseCount),
                        style = MaterialTheme.typography.labelSmall,
                        color = colors.secondaryText,
                    )
                    Text(
                        stringResource(place.certainty.title),
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.Medium,
                        color = if (place.certainty == PlaceCertainty.UNCERTAIN) colors.secondaryText else colors.accent,
                    )
                }
                Button(
                    onClick = { context.open(ExploreRoute.PlacePage(place.id)) },
                    colors = ButtonDefaults.buttonColors(containerColor = colors.accent, contentColor = colors.background),
                ) { Text(stringResource(R.string.map_details)) }
            }
        }
    }

    if (showsKey) {
        AlertDialog(
            onDismissRequest = { showsKey = false },
            confirmButton = { TextButton(onClick = { showsKey = false }) { Text(stringResource(R.string.done), color = colors.accent) } },
            title = { Text(stringResource(R.string.map_key_title)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    PlaceCertainty.entries.forEach { certainty ->
                        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                            Box(Modifier.padding(top = 4.dp).size(12.dp).clip(CircleShape).background(tint(certainty, accent, colors.secondaryText)))
                            Column(Modifier.semantics(mergeDescendants = true) {}) {
                                Text(stringResource(certainty.title), style = MaterialTheme.typography.titleSmall, color = colors.text)
                                Text(stringResource(certainty.explanation), style = MaterialTheme.typography.bodySmall, color = colors.secondaryText)
                            }
                        }
                    }
                    Text(stringResource(R.string.map_key_source), style = MaterialTheme.typography.labelSmall, color = colors.secondaryText)
                }
            },
            containerColor = colors.background,
            titleContentColor = colors.text,
        )
    }
}

/** All Places or one journey, and whether uncertain places show. */
@Composable
private fun JourneyMenu(routes: List<Route>, route: Route?, showsUncertain: Boolean, onRoute: (String?) -> Unit, onUncertain: (Boolean) -> Unit) {
    val colors = LocalReaderColors.current
    var open by remember { mutableStateOf(false) }
    Box {
        Pill((route?.title ?: stringResource(R.string.map_journeys)) + "  ▾") { open = true }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }, containerColor = colors.surface) {
            DropdownMenuItem(text = { Text(check(route == null) + stringResource(R.string.map_all_places)) }, onClick = { open = false; onRoute(null) })
            routes.forEach { item ->
                DropdownMenuItem(text = { Text(check(route?.id == item.id) + item.title) }, onClick = { open = false; onRoute(item.id) })
            }
            HorizontalDivider(color = colors.separator)
            DropdownMenuItem(
                text = { Text(stringResource(R.string.map_show_uncertain)) },
                trailingIcon = {
                    Checkbox(
                        checked = showsUncertain,
                        onCheckedChange = null,
                        colors = CheckboxDefaults.colors(checkedColor = colors.accent),
                    )
                },
                onClick = { onUncertain(!showsUncertain) },
            )
        }
    }
}

private fun check(on: Boolean) = if (on) "✓ " else ""

@Composable
private fun Pill(title: String, onClick: () -> Unit) {
    val colors = LocalReaderColors.current
    Text(
        title,
        style = MaterialTheme.typography.labelLarge,
        fontWeight = FontWeight.SemiBold,
        color = colors.text,
        maxLines = 1,
        modifier = Modifier.shadow(2.dp, CircleShape).clip(CircleShape).background(colors.surface)
            .clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 9.dp),
    )
}

/** The way drawn between the stops: its path where the database has one. */
private fun line(route: Route): List<LatLng> =
    if (route.path.isEmpty()) route.stops.mapNotNull { stop -> stop.latitude?.let { lat -> stop.longitude?.let { LatLng(lat, it) } } }
    else route.path.map { LatLng(it.latitude, it.longitude) }

/** Known places in the accent colour, likely ones paler, uncertain ones grey (as iOS). */
private fun tint(certainty: PlaceCertainty, accent: Color, secondary: Color = Color(0xFF8E8A84)): Color = when (certainty) {
    PlaceCertainty.KNOWN -> accent
    PlaceCertainty.LIKELY -> accent.copy(alpha = 0.55f)
    PlaceCertainty.UNCERTAIN -> secondary
}

/** Like iOS's pointsOfInterest: .excludingAll, so only Bible places carry pins. */
private val noPlacesOfInterest = MapStyleOptions("""[{"featureType":"poi","stylers":[{"visibility":"off"}]},{"featureType":"transit","stylers":[{"visibility":"off"}]}]""")
