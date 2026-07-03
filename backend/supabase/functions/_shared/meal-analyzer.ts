// §11 — Meal photo/text → nutrition estimation. NOT IMPLEMENTED IN V1.
// Everything downstream (diet scoring, food-battle features) codes against
// this interface, so wiring in real analysis later touches exactly this one
// implementation.
export interface MealEstimate {
  calories: number | null
  protein_g: number | null
  carbs_g: number | null
  fat_g: number | null
  confidence: number | null // 0–1
  labels: string[]
}

export interface MealAnalyzer {
  analyze(input: { photoPath?: string; text?: string }): Promise<MealEstimate>
}

export class StubMealAnalyzer implements MealAnalyzer {
  // TODO: real meal analysis — wire in Claude vision here (§11).
  async analyze(_input: { photoPath?: string; text?: string }): Promise<MealEstimate> {
    return { calories: null, protein_g: null, carbs_g: null, fat_g: null, confidence: null, labels: [] }
  }
}

export const mealAnalyzer: MealAnalyzer = new StubMealAnalyzer()
