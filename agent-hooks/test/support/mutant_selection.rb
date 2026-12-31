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
    direct.empty? ? reached : direct
  end
end

Mutant::Selector::ContextMap.prepend(MutantSelection)
