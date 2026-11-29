# frozen_string_literal: true

class TypesenseCharactersIndex < TypesenseBaseIndex
  # The columns this index is built from; a save which touches none of them is not synced
  SYNCED_COLUMNS = %w[id names canonical_name other_names].freeze

  index_name 'characters'

  schema do
    field 'canonical_name', type: 'string'
    field 'names', type: 'object'
    field 'names\..*', type: 'string'
    field 'other_names', type: 'string[]'
    field 'popularity', type: 'int32'
  end

  # How much more a main role counts towards popularity than any other role
  MAIN_ROLE_WEIGHT = 4

  def self.should_sync?(changes)
    changes.keys.intersect?(SYNCED_COLUMNS)
  end

  def index(ids)
    ids.each_slice(1000) do |slice|
      popularity = popularity_of(slice)

      Character.where(id: slice).find_each do |character|
        yield({
          id: character.id.to_s,
          canonical_name: character.canonical_name,
          names: format_localized(character.names).compact_blank,
          other_names: character.other_names.compact_blank,
          popularity: popularity.fetch(character.id, 0),
          created_at: character.created_at.to_i
        }.compact)
      end
    end
  end

  private

  # Characters have no following of their own, so they borrow one from their media: the sum of
  # how many users have each one in their library. A main role counts for more, or the supporting
  # cast of a huge show would outrank the lead of a merely big one.
  #
  # It is only worked out when the character is indexed (a name change, a change to its media
  # links), so CharacterReindexWorker rebuilds the index weekly to catch up with library counts.
  #
  # @return [Hash<Integer, Integer>] popularity by character id; absent if it has no media
  def popularity_of(ids)
    user_count = 'COALESCE(anime.user_count, manga.user_count, dramas.user_count, 0)'
    weight = "CASE role WHEN #{MediaCharacter.roles[:main]} THEN #{MAIN_ROLE_WEIGHT} ELSE 1 END"

    MediaCharacter.where(character_id: ids)
                  .joins("LEFT JOIN anime ON media_type = 'Anime' AND anime.id = media_id")
                  .joins("LEFT JOIN manga ON media_type = 'Manga' AND manga.id = media_id")
                  .joins("LEFT JOIN dramas ON media_type = 'Drama' AND dramas.id = media_id")
                  .group(:character_id)
                  .sum(Arel.sql("#{user_count} * #{weight}"))
                  .transform_values(&:to_i)
  end
end
