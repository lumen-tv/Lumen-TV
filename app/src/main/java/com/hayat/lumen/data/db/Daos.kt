package com.hayat.lumen.data.db

import androidx.room.Dao
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.Query
import androidx.room.Upsert
import kotlinx.coroutines.flow.Flow

// Room generates the implementations at build time (via KSP).
// Returning Flow makes a query live: it re-emits whenever the tables change.

@Dao
interface SourceDao {
    @Query("SELECT * FROM sources ORDER BY id")
    fun observeAll(): Flow<List<SourceEntity>>

    @Query("SELECT * FROM sources ORDER BY id")
    suspend fun all(): List<SourceEntity>

    @Query("SELECT COUNT(*) FROM sources")
    suspend fun count(): Int

    @Query("SELECT * FROM sources WHERE id = :id")
    suspend fun get(id: Long): SourceEntity?

    @Insert
    suspend fun insert(source: SourceEntity): Long

    @Query("UPDATE sources SET generation = :generation, lastRefreshed = :at WHERE id = :id")
    suspend fun markRefreshed(id: Long, generation: Int, at: Long)

    @Query("UPDATE sources SET epgUrl = :epgUrl WHERE id = :id AND epgUrl IS NULL")
    suspend fun setEpgUrlIfMissing(id: Long, epgUrl: String)

    /** A user-entered guide URL; null means "automatic" (the playlist's url-tvg, or Xtream's xmltv.php). */
    @Query("UPDATE sources SET epgUrl = :epgUrl WHERE id = :id")
    suspend fun setEpgUrl(id: Long, epgUrl: String?)

    @Query("UPDATE sources SET hidden = :hidden WHERE id = :id")
    suspend fun setHidden(id: Long, hidden: Boolean)

    @Query("UPDATE sources SET name = :name WHERE id = :id")
    suspend fun rename(id: Long, name: String)

    /** A new link or login. The next refresh imports from it. */
    @Query("UPDATE sources SET type = :type, url = :url, username = :username, password = :password WHERE id = :id")
    suspend fun setConnection(id: Long, type: SourceType, url: String, username: String?, password: String?)

    @Query("DELETE FROM sources WHERE id = :id")
    suspend fun delete(id: Long)
}

@Dao
interface ChannelDao {
    @Insert
    suspend fun insertChannels(channels: List<ChannelEntity>)

    @Insert
    suspend fun insertGroups(groups: List<ChannelGroupEntity>)

    /** Live rows only ever come from a source's current generation. Hidden playlists and categories are left out. */
    @Query(
        """
        SELECT g.sourceId, s.name AS sourceName, g.name, COALESCE((SELECT r.label FROM renamed_groups r WHERE r.sourceId = g.sourceId AND r.groupName = g.name), g.name) AS label, g.channelCount
        FROM channel_groups g JOIN sources s ON s.id = g.sourceId AND s.generation = g.generation
        WHERE s.hidden = 0
            AND NOT EXISTS(SELECT 1 FROM hidden_groups h WHERE h.sourceId = g.sourceId AND h.groupName = g.name)
        ORDER BY g.sourceId, g.playlistOrder
        """,
    )
    fun observeGroups(): Flow<List<GroupRow>>

    /** Every category, hidden or not, for Manage categories. */
    @Query(
        """
        SELECT g.sourceId, g.name, COALESCE((SELECT r.label FROM renamed_groups r WHERE r.sourceId = g.sourceId AND r.groupName = g.name), g.name) AS label, g.channelCount,
            EXISTS(SELECT 1 FROM hidden_groups h WHERE h.sourceId = g.sourceId AND h.groupName = g.name) AS hidden
        FROM channel_groups g JOIN sources s ON s.id = g.sourceId AND s.generation = g.generation
        ORDER BY g.sourceId, g.playlistOrder
        """,
    )
    fun observeCategories(): Flow<List<CategoryRow>>

    @Query(
        """
        SELECT c.id, c.name, c.number, c.logoUrl, c.playlistOrder,
            EXISTS(SELECT 1 FROM favourites f WHERE f.sourceId = c.sourceId AND f.stableKey = c.stableKey) AS favourite
        FROM channels c JOIN sources s ON s.id = c.sourceId AND s.generation = c.generation
        WHERE c.sourceId = :sourceId AND c.groupName = :groupName
        ORDER BY c.playlistOrder
        """,
    )
    suspend fun inGroup(sourceId: Long, groupName: String): List<ChannelRow>

    @Query("SELECT * FROM channels WHERE id = :id")
    suspend fun get(id: Long): ChannelEntity?

    @Query(
        """
        SELECT c.id, c.name, c.number, c.streamUrl, c.groupName,
            COALESCE((SELECT r.label FROM renamed_groups r WHERE r.sourceId = c.sourceId AND r.groupName = c.groupName), c.groupName) AS groupLabel,
            c.playlistOrder, c.logoUrl
        FROM channels c JOIN sources s ON s.id = c.sourceId AND s.generation = c.generation
        WHERE c.sourceId = :sourceId AND c.groupName = :groupName
        ORDER BY c.playlistOrder
        """,
    )
    suspend fun playableInGroup(sourceId: Long, groupName: String): List<PlayableChannel>

    @Query("DELETE FROM channels WHERE sourceId = :sourceId AND generation != :keep")
    suspend fun deleteChannelsExcept(sourceId: Long, keep: Int)

    @Query("DELETE FROM channel_groups WHERE sourceId = :sourceId AND generation != :keep")
    suspend fun deleteGroupsExcept(sourceId: Long, keep: Int)

    @Query("DELETE FROM channels WHERE sourceId = :sourceId AND generation = :generation")
    suspend fun deleteChannelsOf(sourceId: Long, generation: Int)

    @Query("DELETE FROM channels WHERE sourceId = :sourceId")
    suspend fun deleteAllChannels(sourceId: Long)

    @Query("DELETE FROM channel_groups WHERE sourceId = :sourceId")
    suspend fun deleteAllGroups(sourceId: Long)
}

@Dao
interface EpgDao {
    @Insert
    suspend fun insertProgrammes(programmes: List<ProgrammeEntity>)

    @Query("SELECT * FROM epg_state WHERE sourceId = :sourceId")
    suspend fun state(sourceId: Long): EpgStateEntity?

    @Query("SELECT * FROM epg_state")
    fun observeStates(): Flow<List<EpgStateEntity>>

    @Upsert
    suspend fun upsertState(state: EpgStateEntity)

    @Query("UPDATE epg_state SET error = :error WHERE sourceId = :sourceId")
    suspend fun setError(sourceId: Long, error: String?)

    @Query("DELETE FROM programmes WHERE sourceId = :sourceId AND batch != :keep")
    suspend fun deleteProgrammesExcept(sourceId: Long, keep: Long)

    @Query("DELETE FROM programmes WHERE sourceId = :sourceId AND batch = :batch")
    suspend fun deleteBatch(sourceId: Long, batch: Long)

    @Query("DELETE FROM programmes WHERE sourceId = :sourceId")
    suspend fun deleteAllProgrammes(sourceId: Long)

    @Query("DELETE FROM epg_state WHERE sourceId = :sourceId")
    suspend fun deleteState(sourceId: Long)

    /**
     * Lowercased guide ids of a source's current channels: the only ones worth storing programmes for.
     * Channels in hidden categories are skipped (fewer rows on the 2 GB TV), unless they're favourites,
     * which still show on Home with what's on.
     */
    @Query(
        """
        SELECT DISTINCT lower(c.tvgId) FROM channels c JOIN sources s ON s.id = c.sourceId AND s.generation = c.generation
        WHERE c.sourceId = :sourceId AND c.tvgId IS NOT NULL AND c.tvgId != ''
            AND (
                NOT EXISTS(SELECT 1 FROM hidden_groups h WHERE h.sourceId = c.sourceId AND h.groupName = c.groupName)
                OR EXISTS(SELECT 1 FROM favourites f WHERE f.sourceId = c.sourceId AND f.stableKey = c.stableKey)
            )
        """,
    )
    suspend fun guideKeys(sourceId: Long): List<String>

    // The two queries below return programmes overlapping [now, until), oldest first per channel.
    // EpgRepository re-runs them when a finished import swaps the guide in (see `watching`).

    @Query(
        """
        SELECT c.id AS channelId, p.title, p.description, p.start, p.stop
        FROM channels c
        JOIN sources s ON s.id = c.sourceId AND s.generation = c.generation
        JOIN epg_state e ON e.sourceId = c.sourceId
        JOIN programmes p ON p.sourceId = c.sourceId AND p.batch = e.batch AND p.channelKey = lower(c.tvgId)
        WHERE c.sourceId = :sourceId AND c.groupName = :groupName AND p.stop > :now AND p.start < :until
        ORDER BY c.id, p.start
        """,
    )
    suspend fun forGroup(sourceId: Long, groupName: String, now: Long, until: Long): List<ChannelProgramme>

    @Query(
        """
        SELECT c.id AS channelId, p.title, p.description, p.start, p.stop
        FROM channels c
        JOIN epg_state e ON e.sourceId = c.sourceId
        JOIN programmes p ON p.sourceId = c.sourceId AND p.batch = e.batch AND p.channelKey = lower(c.tvgId)
        WHERE c.id IN (:channelIds) AND p.stop > :now AND p.start < :until
        ORDER BY c.id, p.start
        """,
    )
    suspend fun forChannels(channelIds: List<Long>, now: Long, until: Long): List<ChannelProgramme>
}

/**
 * Favourites join to the channel rows of the source's current generation, so a favourite
 * whose channel vanished from the playlist just doesn't show (and comes back if it returns).
 * Favourites in a hidden category still show (they were picked on purpose); a hidden playlist hides its favourites.
 */
@Dao
interface FavouriteDao {
    @Query(
        """
        SELECT c.id, c.sourceId, c.stableKey, c.name, c.number, c.logoUrl
        FROM favourites f
        JOIN sources s ON s.id = f.sourceId AND s.hidden = 0
        JOIN channels c ON c.sourceId = f.sourceId AND c.stableKey = f.stableKey AND c.generation = s.generation
        ORDER BY f.position
        """,
    )
    suspend fun all(): List<FavouriteRow>

    @Query(
        """
        SELECT c.id, c.name, c.number, c.streamUrl, c.groupName,
            COALESCE((SELECT r.label FROM renamed_groups r WHERE r.sourceId = c.sourceId AND r.groupName = c.groupName), c.groupName) AS groupLabel,
            c.playlistOrder, c.logoUrl
        FROM favourites f
        JOIN sources s ON s.id = f.sourceId AND s.hidden = 0
        JOIN channels c ON c.sourceId = f.sourceId AND c.stableKey = f.stableKey AND c.generation = s.generation
        ORDER BY f.position
        """,
    )
    suspend fun playable(): List<PlayableChannel>

    @Query("SELECT EXISTS(SELECT 1 FROM favourites WHERE sourceId = :sourceId AND stableKey = :stableKey)")
    suspend fun contains(sourceId: Long, stableKey: String): Boolean

    @Query(
        """
        INSERT OR IGNORE INTO favourites (sourceId, stableKey, position, addedAt)
        VALUES (:sourceId, :stableKey, (SELECT COALESCE(MAX(position), -1) + 1 FROM favourites), :at)
        """,
    )
    suspend fun add(sourceId: Long, stableKey: String, at: Long)

    @Query("DELETE FROM favourites WHERE sourceId = :sourceId AND stableKey = :stableKey")
    suspend fun remove(sourceId: Long, stableKey: String)

    @Query("UPDATE favourites SET position = :position WHERE sourceId = :sourceId AND stableKey = :stableKey")
    suspend fun setPosition(sourceId: Long, stableKey: String, position: Int)

    @Query("DELETE FROM favourites WHERE sourceId = :sourceId")
    suspend fun removeAllOf(sourceId: Long)
}

@Dao
interface RenameDao {
    @Upsert
    suspend fun renameGroup(rename: RenamedGroupEntity)

    @Query("DELETE FROM renamed_groups WHERE sourceId = :sourceId AND groupName = :groupName")
    suspend fun resetGroup(sourceId: Long, groupName: String)

    @Upsert
    suspend fun renameVodCategory(rename: RenamedVodCategoryEntity)

    @Query("DELETE FROM renamed_vod_categories WHERE sourceId = :sourceId AND kind = :kind AND categoryId = :categoryId")
    suspend fun resetVodCategory(sourceId: Long, kind: VodKind, categoryId: String)

    @Query("DELETE FROM renamed_groups WHERE sourceId = :sourceId")
    suspend fun removeGroupsOf(sourceId: Long)

    @Query("DELETE FROM renamed_vod_categories WHERE sourceId = :sourceId")
    suspend fun removeVodCategoriesOf(sourceId: Long)
}

@Dao
interface HiddenDao {
    @Insert(onConflict = OnConflictStrategy.IGNORE)
    suspend fun hide(groups: List<HiddenGroupEntity>)

    @Query("DELETE FROM hidden_groups WHERE sourceId = :sourceId AND groupName IN (:names)")
    suspend fun show(sourceId: Long, names: List<String>)

    @Query("DELETE FROM hidden_groups WHERE sourceId = :sourceId")
    suspend fun removeAllOf(sourceId: Long)
}
