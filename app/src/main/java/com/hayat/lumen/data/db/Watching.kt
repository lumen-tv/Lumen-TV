package com.hayat.lumen.data.db

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.flow.map

/**
 * A live query that re-runs only when one of [tables] changes, instead of whenever any table it
 * reads does (what a Room `Flow` query does).
 *
 * For queries that read the big imported tables (channels, programmes, movies, series). Imports
 * write those in hundreds of small batches under a new generation that no query shows until the
 * last step, which changes `sources` or `epg_state`. Watching the big tables re-ran every query on
 * screen after each batch, for the same answer; watching those two is enough.
 */
fun <T> LumenDatabase.watching(vararg tables: String, query: suspend () -> T): Flow<T> =
    invalidationTracker.createFlow(*tables).conflate().map { query() }
