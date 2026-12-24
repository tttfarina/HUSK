import Foundation

/// The dishes and lists the app starts with. Written in advance; the person changes or deletes them freely.
enum ReadySamples {
    private typealias Line = (french: String, english: String, value: Double, unit: ShoppingUnit, kind: (String, String)?)

    static func all(french: Bool) -> [ReadyList] {
        func lines(_ entries: [Line], atHome: Set<Int> = []) -> [ReadyLine] {
            entries.enumerated().map { index, line in
                ReadyLine(
                    name: french ? line.french : line.english, amount: ShoppingAmount(line.value, line.unit),
                    kind: line.kind.map { french ? $0.0 : $0.1 }, isAtHome: atHome.contains(index))
            }
        }
        func dish(
            _ name: (String, String), _ drawing: String, _ servings: Int, _ minutes: Int, _ entries: [Line],
            home: Set<Int> = [], _ steps: [(String, String, Int)]
        ) -> ReadyList {
            ReadyList(
                name: french ? name.0 : name.1, isDish: true, drawing: drawing, servings: servings, minutes: minutes,
                lines: lines(entries, atHome: home),
                steps: steps.map { ReadyStep(text: french ? $0.0 : $0.1, minutes: $0.2) }, position: 0)
        }
        func list(_ name: (String, String), _ entries: [Line]) -> ReadyList {
            ReadyList(name: french ? name.0 : name.1, isDish: false, lines: lines(entries), position: 0)
        }
        return [
            dish(("Lasagnes", "Lasagne"), "las", 4, 75, [
                ("Pâtes à lasagnes", "Pasta sheets", 250, .gram, nil), ("Bœuf haché", "Minced beef", 400, .gram, nil),
                ("Tomates", "Tomatoes", 6, .piece, nil), ("Mozzarella", "Mozzarella cheese", 2, .piece, nil),
                ("Oignons", "Onions", 2, .piece, nil), ("Lait", "Milk", 50, .centilitre, nil),
                ("Farine", "Flour", 40, .gram, nil), ("Basilic", "Basil", 1, .bunch, nil)
            ], home: [4, 6], [
                ("Faire revenir les oignons et la viande.", "Fry the onions and the meat.", 10),
                ("Ajouter les tomates, laisser mijoter.", "Add the tomatoes and let simmer.", 25),
                ("Monter les couches et enfourner.", "Build the layers and bake.", 40)
            ]),
            dish(("Curry végétal", "Veggie curry"), "cur", 3, 30, [
                ("Pois chiches", "Chickpeas", 400, .gram, nil), ("Lait de coco", "Coconut milk", 40, .centilitre, nil),
                ("Épinards", "Spinach", 200, .gram, nil), ("Oignons", "Onions", 1, .piece, nil),
                ("Riz", "Rice", 250, .gram, nil), ("Curry", "Curry powder", 2, .spoon, nil)
            ], home: [3, 4, 5], [
                ("Faire dorer l’oignon avec le curry.", "Brown the onion with the curry.", 5),
                ("Ajouter le reste, laisser frémir.", "Add the rest and let simmer.", 20)
            ]),
            dish(("Omelette aux herbes", "Herb omelette"), "ome", 2, 12, [
                ("Œufs", "Eggs", 5, .piece, nil), ("Ciboulette", "Chives", 1, .bunch, nil),
                ("Beurre", "Butter", 20, .gram, nil), ("Salade", "Salad", 1, .piece, nil)
            ], home: [2], [
                ("Battre les œufs avec les herbes.", "Beat the eggs with the herbs.", 2),
                ("Cuire à feu doux.", "Cook over a low heat.", 6)
            ]),
            dish(("Pâtes au pesto", "Pesto pasta"), "pes", 2, 15, [
                ("Pâtes", "Pasta", 250, .gram, nil), ("Pesto", "Pesto", 1, .jar, nil),
                ("Parmesan", "Parmesan", 50, .gram, nil), ("Tomates", "Tomatoes", 3, .piece, nil)
            ], [
                ("Cuire les pâtes.", "Cook the pasta.", 10), ("Mélanger au pesto.", "Stir in the pesto.", 2)
            ]),
            dish(("Crêpes", "Pancakes"), "cre", 4, 30, [
                ("Farine", "Flour", 250, .gram, nil), ("Œufs", "Eggs", 4, .piece, nil),
                ("Lait", "Milk", 50, .centilitre, nil), ("Beurre", "Butter", 50, .gram, nil),
                ("Sucre", "Sugar", 2, .spoon, nil)
            ], home: [4], [
                ("Mélanger et laisser reposer.", "Mix and let rest.", 15), ("Cuire les crêpes.", "Cook the pancakes.", 15)
            ]),
            dish(("Raclette", "Raclette"), "rac", 4, 30, [
                ("Fromage à raclette", "Raclette cheese", 800, .gram, nil),
                ("Pommes de terre", "Potatoes", 12, .piece, nil), ("Jambon", "Ham", 8, .slice, nil),
                ("Cornichons", "Gherkins", 1, .jar, nil), ("Salade", "Salad", 1, .piece, nil)
            ], [("Cuire les pommes de terre.", "Boil the potatoes.", 25)]),
            dish(("Salade de lentilles", "Lentil salad"), "sal", 2, 25, [
                ("Lentilles", "Lentils", 200, .gram, nil), ("Feta", "Feta", 150, .gram, nil),
                ("Tomates", "Tomatoes", 3, .piece, nil), ("Concombre", "Cucumber", 1, .piece, nil),
                ("Huile d’olive", "Olive oil", 2, .spoon, nil)
            ], home: [4], [
                ("Cuire les lentilles.", "Cook the lentils.", 20), ("Tout mélanger.", "Mix everything.", 5)
            ]),
            list(("Ménage", "Cleaning"), [
                ("Lessive", "Laundry detergent", 1, .piece, ("liquide", "liquid")),
                ("Liquide vaisselle", "Dish soap", 1, .piece, nil),
                ("Éponges", "Sponges", 3, .piece, ("grattantes", "scouring")),
                ("Sacs poubelle", "Bin bags", 1, .pack, ("50 litres", "50 litres")),
                ("Papier toilette", "Toilet paper", 2, .pack, nil), ("Nettoyant", "Cleaner", 1, .piece, nil)
            ]),
            list(("Hygiène et beauté", "Hygiene and beauty"), [
                ("Dentifrice", "Toothpaste", 2, .piece, nil), ("Shampoing", "Shampoo", 1, .piece, ("doux", "gentle")),
                ("Gel douche", "Shower gel", 2, .piece, nil), ("Déodorant", "Deodorant", 1, .piece, nil),
                ("Mouchoirs", "Tissues", 1, .pack, nil), ("Crème visage", "Face cream", 1, .piece, nil)
            ]),
            list(("Rentrée scolaire", "Back to school"), [
                ("Cahiers", "Notebooks", 5, .piece, ("grands carreaux", "lined")),
                ("Stylos", "Pens", 4, .piece, ("bleus", "blue")), ("Crayons", "Pencils", 6, .piece, nil),
                ("Colle", "Glue", 2, .piece, nil), ("Règle", "Ruler", 1, .piece, nil), ("Gomme", "Eraser", 1, .piece, nil)
            ]),
            list(("Bureau", "Office"), [
                ("Feuilles", "Paper sheets", 2, .pack, ("petits carreaux", "squared")),
                ("Stylos", "Pens", 5, .piece, ("noirs", "black")), ("Classeur", "Binder", 2, .piece, nil),
                ("Ciseaux", "Scissors", 1, .piece, nil)
            ])
        ]
    }
}
