package uk.vojt.denis.inventario

import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.grid.LazyGridScope
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier

/** A server list that loads page by page as the user scrolls. */
internal class Paged<T> {
    var rows by mutableStateOf<List<T>?>(null)
    var more by mutableStateOf(false)
    var failure by mutableStateOf<Failure?>(null)
    var pulled by mutableStateOf(false)
    var page by mutableIntStateOf(1)
    var attempt by mutableIntStateOf(0)

    fun retry() { attempt++ }
}

/** The list for [keys]. A change of [reload] reads it again and keeps the old rows on the screen until then. */
@Composable
internal fun <T> rememberPaged(vararg keys: Any?, reload: Int, wait: Long = 0, load: suspend (Int) -> Page<T>): Paged<T> {
    val list = remember(*keys) { Paged<T>() }
    val latest by rememberUpdatedState(load)
    LaunchedEffect(list, reload) {
        list.page = 1
        list.attempt++
    }
    LaunchedEffect(list, list.page, list.attempt) {
        if (list.attempt == 0) return@LaunchedEffect
        list.failure = null
        val page = list.page
        if (page == 1) kotlinx.coroutines.delay(wait)
        try {
            attempt({ list.failure = it }) {
                val result = latest(page)
                list.rows = if (page == 1) result.entries else (list.rows.orEmpty() + result.entries).distinct()
                list.more = result.hasMore
            }
        } finally { list.pulled = false }
    }
    return list
}

internal fun <T> LazyListScope.paged(
    list: Paged<T>, key: (T) -> Any, empty: @Composable () -> Unit, row: @Composable (T) -> Unit,
) {
    val rows = list.rows
    if (rows == null) item(key = "loading") { if (list.failure == null) SkeletonRows() }
    else if (rows.isEmpty() && list.failure == null) item(key = "empty") { empty() }
    items(rows.orEmpty(), key = key) { Box(Modifier.animateItem(fadeInSpec = null)) { row(it) } }
    if (list.failure != null) item(key = "failure") { FailureRow(list.failure, list::retry) }
    else if (list.more && rows != null) item(key = "more") {
        LaunchedEffect(rows.size) { list.page++ }
        LoadMoreRow(null) {}
    }
}

/** The same list in columns. */
internal fun <T> LazyGridScope.paged(
    list: Paged<T>, key: (T) -> Any, empty: @Composable () -> Unit, row: @Composable (T) -> Unit,
) {
    val rows = list.rows
    if (rows == null) item(key = "loading", span = FullRow) { if (list.failure == null) SkeletonRows() }
    else if (rows.isEmpty() && list.failure == null) item(key = "empty", span = FullRow) { empty() }
    items(rows.orEmpty(), key = key) { Box(Modifier.animateItem(fadeInSpec = null)) { row(it) } }
    if (list.failure != null) item(key = "failure", span = FullRow) { FailureRow(list.failure, list::retry) }
    else if (list.more && rows != null) item(key = "more", span = FullRow) {
        LaunchedEffect(rows.size) { list.page++ }
        LoadMoreRow(null) {}
    }
}
