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
  end

  def self.should_sync?(changes)
    changes.keys.intersect?(SYNCED_COLUMNS)
  end

  def index(ids)
    Character.where(id: ids).find_each do |character|
      yield({
        id: character.id.to_s,
        canonical_name: character.canonical_name,
        names: format_localized(character.names).compact_blank,
        other_names: character.other_names.compact_blank,
        created_at: character.created_at.to_i
      }.compact)
    end
  end
end
