# Mutant 0.17 uses cover declarations to order recorded tests, not to filter them.
module MutantSelection
  def call(subject)
    reached = super
    direct =
      if subject.expression.syntax.start_with?("AgentHooks::Guard::Policies::")
        reached & fallback.call(subject)
      else
        reached.select { |test| test.expressions.include?(subject.expression) }
      end
    tests = direct.empty? ? reached : direct
    table = context_map.tables[File.expand_path(subject.source_path)]
    return tests unless table

    # In Mutant's coverage map, bit zero represents source line one.
    lines = subject.source_lines
    unseen = (1 << lines.end) - (1 << (lines.begin - 1))
    first, rest =
      tests.partition do |test|
        covered = table.fetch(context_map.normalize(test.location), 0)
        new_lines = unseen & covered
        unseen &= ~covered
        !new_lines.zero?
      end
    first + rest
  end
end

Mutant::Selector::ContextMap.prepend(MutantSelection)
