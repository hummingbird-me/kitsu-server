# frozen_string_literal: true

class CharacterSearchService < TypesenseSearchService
  # Runs the search and returns the list of matching characters in order by
  # their relevance to the query.
  #
  # @return [Array<Character>] the list of matching characters
  def to_a
    # Skips any the index still holds after they left the database
    result_ids.filter_map { |id| result_characters[id.to_i] }
  end

  def query_results
    @query_results ||= query.include_fields(:id).load
  end

  private

  def result_characters
    @result_characters ||= Character.where(id: result_ids).index_by(&:id)
  end

  def result_ids
    @result_ids ||= query_results.hits.map { |res| res.document['id'] }
  end

  def query
    @query ||= begin
      query = TypesenseCharactersIndex.search(
        query: filters[:name]&.join(' ') || '',
        query_by: {
          'canonical_name' => 4,
          'names.*' => 3,
          'other_names' => 2,
          # So that "ichigo bleach" finds the Ichigo who is in Bleach
          'media_titles.*' => 1
        }
      ).set(
        # Typesense would otherwise put every character called just "Sakura" ahead of Sakura
        # Haruno, for matching the whole name. Popularity is the better way to tell them apart.
        prioritize_exact_match: false,
        prioritize_num_matching_fields: false
      )
      query = apply_order_to(query) if orders
      query = apply_page_to(query)
      query = apply_per_to(query)
      query
    end
  end

  def apply_order_to(scope)
    # Plenty of characters share a name, so among equally good matches the best-known comes first
    sorts = orders.flat_map do |field, direction|
      tiebreak = field == '_text_match' ? [['popularity', direction]] : []
      [[field, direction], *tiebreak]
    end
    scope.sort(sorts.to_h)
  end
end
