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

    /** The last page that arrived, and the one that is wanted. */
    var loaded by mutableIntStateOf(0)
    var page by mutableIntStateOf(1)
    var attempt by mutableIntStateOf(0)

    fun retry() { attempt++ }

    /** Reads the pages that are here one more time. */
    fun again() { loaded = 0; attempt++ }

    /** Asks for the next page, unless one is on its way. */
    fun next() { if (page == loaded) page++ }
}

/**
 * The list for [keys]. A change of [reload] reads it again, as far as it was read before, and keeps the old rows on the screen
 * until then. A row that moved to another page between two requests comes once: [key] tells the rows apart.
 */
@Composable
internal fun <T> rememberPaged(
    vararg keys: Any?, reload: Int, key: (T) -> Any, wait: Long = 0, load: suspend (Int) -> Page<T>,
): Paged<T> {
    val list = remember(*keys) { Paged<T>() }
    val latest by rememberUpdatedState(load)
    LaunchedEffect(list, reload) { list.again() }
    LaunchedEffect(list, list.page, list.attempt) {
        if (list.attempt == 0) return@LaunchedEffect
        list.failure = null
        val last = list.page
        val again = list.loaded == 0
        if (again) kotlinx.coroutines.delay(wait)
        try {
            attempt({ list.failure = it }) {
                val found = if (again) mutableListOf() else list.rows.orEmpty().toMutableList()
                var number = if (again) 1 else last
                do {
                    val result = latest(number)
                    found += result.entries
                    list.more = result.hasMore
                } while (result.hasMore && number++ < last)
                list.rows = found.distinctBy(key)
                list.loaded = last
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
        LaunchedEffect(list.loaded) { list.next() }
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
        LaunchedEffect(list.loaded) { list.next() }
        LoadMoreRow(null) {}
    }
}
