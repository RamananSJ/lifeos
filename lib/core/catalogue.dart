import 'models.dart';

/// Suggested subscriptions. Prices are left out because they change and depend on the plan.
const subscriptionIdeas = [
  'Netflix', 'Prime Video', 'JioHotstar', 'YouTube Premium', 'Spotify', 'SonyLIV', 'ZEE5', 'Sun NXT', 'Aha', 'Apple Music',
  'iCloud+', 'Google One', 'ChatGPT', 'Claude', 'Mobile recharge', 'Wi-Fi', 'Gym',
];

const outingIdeas = ['Food', 'Cab', 'Tickets', 'Snacks', 'Petrol', 'Parking', 'Stay', 'Shopping'];

/// Days a month planned for cooking at home.
const cookTarget = 15;

/// Bought fresh, so listed first when shopping. Other groups are staples to check at home.
const freshGroups = {'Vegetables', 'Greens and herbs', 'Fruit', 'Dairy, eggs and meat'};

/// Every ingredient that can be selected, with its unit and the size of one tap on + or -.
const Map<String, List<(String, String, int)>> ingredients = {
  'Vegetables': [
    ('Onion', 'g', 50), ('Small onion', 'g', 50), ('Tomato', 'g', 50), ('Potato', 'g', 50), ('Carrot', 'g', 50), ('Beans', 'g', 50),
    ('Beetroot', 'g', 50), ('Cabbage', 'g', 50), ('Cauliflower', 'g', 50), ('Capsicum', 'g', 50), ('Brinjal', 'g', 50),
    ("Lady's finger", 'g', 50), ('Drumstick', 'pcs', 1), ('Radish', 'g', 50), ('Pumpkin', 'g', 50), ('Bottle gourd', 'g', 50),
    ('Ridge gourd', 'g', 50), ('Snake gourd', 'g', 50), ('Bitter gourd', 'g', 50), ('Ash gourd', 'g', 50), ('Chow chow', 'g', 50),
    ('Cucumber', 'g', 50), ('Green peas', 'g', 50), ('Mushroom', 'g', 50), ('Sweet corn', 'g', 50), ('Broad beans', 'g', 50),
    ('Cluster beans', 'g', 50), ('Ivy gourd', 'g', 50), ('Raw banana', 'pcs', 1), ('Sweet potato', 'g', 50), ('Yam', 'g', 50),
    ('Green chilli', 'pcs', 1), ('Ginger', 'g', 5), ('Garlic', 'g', 5),
  ],
  'Greens and herbs': [
    ('Spinach', 'g', 50), ('Drumstick leaves', 'g', 50), ('Amaranth greens', 'g', 50), ('Fenugreek leaves', 'g', 50),
    ('Coriander leaves', 'g', 10), ('Curry leaves', 'g', 5), ('Mint', 'g', 10),
  ],
  'Fruit': [('Lemon', 'pcs', 1), ('Coconut', 'g', 25), ('Banana', 'pcs', 1), ('Apple', 'pcs', 1), ('Raw mango', 'g', 50)],
  'Dairy, eggs and meat': [
    ('Milk', 'ml', 50), ('Curd', 'g', 50), ('Paneer', 'g', 50), ('Butter', 'g', 5), ('Ghee', 'g', 5), ('Cheese', 'g', 10),
    ('Egg', 'pcs', 1), ('Chicken', 'g', 50), ('Mutton', 'g', 50), ('Fish', 'g', 50), ('Prawns', 'g', 50),
  ],
  'Rice, flour and grains': [
    ('Rice', 'g', 25), ('Basmati rice', 'g', 25), ('Idli dosa batter', 'g', 50), ('Wheat flour', 'g', 25), ('Rava', 'g', 25),
    ('Poha', 'g', 25), ('Vermicelli', 'g', 25), ('Oats', 'g', 10), ('Ragi flour', 'g', 25), ('Bread', 'pcs', 1), ('Noodles', 'g', 35),
  ],
  'Dals and nuts': [
    ('Toor dal', 'g', 10), ('Moong dal', 'g', 10), ('Urad dal', 'g', 5), ('Chana dal', 'g', 5), ('Chickpeas', 'g', 25),
    ('Rajma', 'g', 25), ('Green gram', 'g', 25), ('Peanuts', 'g', 10), ('Cashew', 'g', 5), ('Peanut butter', 'g', 10),
  ],
  'Spices and oils': [
    ('Cooking oil', 'ml', 5), ('Tamarind', 'g', 5), ('Sambar powder', 'g', 5), ('Rasam powder', 'g', 5), ('Chilli powder', 'g', 5),
    ('Turmeric', 'g', 1), ('Garam masala', 'g', 5), ('Pepper', 'g', 1), ('Cumin', 'g', 1), ('Mustard', 'g', 1), ('Salt', 'g', 5),
    ('Sugar', 'g', 5), ('Jaggery', 'g', 5), ('Soy sauce', 'ml', 5),
  ],
};

final Map<String, String> ingredientGroup = {
  for (final g in ingredients.entries)
    for (final (name, _, _) in g.value) name: g.key,
};

/// "750 g", "1.2 kg" or "3 pcs".
String quantityLabel(int q, String unit) => switch (unit) {
  'g' when q >= 1000 => '${_short(q / 1000)} kg',
  'ml' when q >= 1000 => '${_short(q / 1000)} L',
  _ => '$q $unit',
};
String _short(double v) => v.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');

Json _dish(String name, List<String> meals, Map<String, int> items) => {
  'name': name, 'meals': meals,
  'ingredients': [for (final e in items.entries) {'n': e.key, 'q': e.value, 'u': _units[e.key]!}],
};
final _units = {
  for (final g in ingredients.values)
    for (final (name, unit, _) in g) name: unit,
};

const _b = ['breakfast'], _l = ['lunch'], _d = ['dinner'], _bd = ['breakfast', 'dinner'], _ld = ['lunch', 'dinner'];

/// Estimated quantities for one person, used until the user's own food document replaces them.
final List<Json> starterDishes = [
  _dish('Idli and sambar', _bd, {'Idli dosa batter': 200, 'Toor dal': 30, 'Small onion': 50, 'Tomato': 50, 'Carrot': 50, 'Drumstick': 1, 'Tamarind': 5, 'Sambar powder': 5}),
  _dish('Dosa and coconut chutney', _bd, {'Idli dosa batter': 200, 'Coconut': 50, 'Green chilli': 2, 'Curry leaves': 5, 'Cooking oil': 10}),
  _dish('Dosa and tomato chutney', _bd, {'Idli dosa batter': 200, 'Tomato': 100, 'Onion': 50, 'Garlic': 5, 'Cooking oil': 10}),
  _dish('Vegetable upma', _bd, {'Rava': 75, 'Onion': 50, 'Carrot': 50, 'Beans': 50, 'Green chilli': 2, 'Cooking oil': 10}),
  _dish('Pongal', _b, {'Rice': 50, 'Moong dal': 30, 'Ghee': 10, 'Pepper': 2, 'Ginger': 5, 'Cashew': 5}),
  _dish('Poha', _b, {'Poha': 75, 'Onion': 50, 'Potato': 50, 'Peanuts': 10, 'Green chilli': 2, 'Lemon': 1}),
  _dish('Oats and banana', _b, {'Oats': 50, 'Milk': 200, 'Banana': 1}),
  _dish('Bread omelette', _bd, {'Bread': 3, 'Egg': 2, 'Onion': 50, 'Green chilli': 1, 'Cooking oil': 5}),
  _dish('Chapati and vegetable kurma', _bd, {'Wheat flour': 100, 'Onion': 50, 'Tomato': 50, 'Carrot': 50, 'Beans': 50, 'Potato': 50, 'Coconut': 25}),
  _dish('Chapati and paneer masala', _ld, {'Wheat flour': 100, 'Paneer': 100, 'Onion': 100, 'Tomato': 100, 'Garam masala': 5, 'Cooking oil': 10}),
  _dish('Rice, sambar and beans poriyal', _ld, {'Rice': 100, 'Toor dal': 40, 'Small onion': 50, 'Tomato': 50, 'Drumstick': 1, 'Tamarind': 5, 'Sambar powder': 5, 'Beans': 100, 'Coconut': 25}),
  _dish('Rice, rasam and potato fry', _ld, {'Rice': 100, 'Tomato': 100, 'Tamarind': 5, 'Rasam powder': 5, 'Garlic': 5, 'Potato': 150, 'Cooking oil': 10}),
  _dish('Rice, dal and cabbage poriyal', _ld, {'Rice': 100, 'Toor dal': 50, 'Tomato': 50, 'Onion': 50, 'Cabbage': 100, 'Coconut': 25}),
  _dish('Rice, vatha kuzhambu and beetroot poriyal', _ld, {'Rice': 100, 'Small onion': 100, 'Garlic': 10, 'Tamarind': 10, 'Sambar powder': 10, 'Beetroot': 100}),
  _dish('Rice, keerai kootu', _l, {'Rice': 100, 'Spinach': 150, 'Moong dal': 30, 'Garlic': 5, 'Coconut': 25}),
  _dish("Rice and lady's finger curry", _ld, {'Rice': 100, "Lady's finger": 150, 'Onion': 50, 'Tomato': 50, 'Tamarind': 5}),
  _dish('Lemon rice', _l, {'Rice': 100, 'Lemon': 1, 'Peanuts': 15, 'Green chilli': 2, 'Curry leaves': 5}),
  _dish('Tomato rice', _ld, {'Rice': 100, 'Tomato': 150, 'Onion': 50, 'Garlic': 5, 'Coriander leaves': 10}),
  _dish('Curd rice', _ld, {'Rice': 100, 'Curd': 150, 'Carrot': 50, 'Green chilli': 1, 'Curry leaves': 5}),
  _dish('Vegetable biryani', _ld, {'Basmati rice': 100, 'Onion': 100, 'Tomato': 50, 'Carrot': 50, 'Beans': 50, 'Green peas': 50, 'Mint': 10, 'Curd': 50}),
  _dish('Chicken curry and rice', _ld, {'Rice': 100, 'Chicken': 200, 'Onion': 100, 'Tomato': 100, 'Ginger': 5, 'Garlic': 10, 'Chilli powder': 5}),
  _dish('Egg curry and rice', _ld, {'Rice': 100, 'Egg': 2, 'Onion': 100, 'Tomato': 100, 'Garlic': 5, 'Chilli powder': 5}),
  _dish('Vegetable noodles', _d, {'Noodles': 70, 'Onion': 50, 'Carrot': 50, 'Capsicum': 50, 'Cabbage': 50, 'Soy sauce': 10}),
  _dish('Vermicelli upma', _bd, {'Vermicelli': 75, 'Onion': 50, 'Carrot': 50, 'Green peas': 50, 'Green chilli': 2}),
];

const tracks = {'dsa': 'Coding and DSA', 'design': 'System design', 'cloud': 'Cloud and DevOps', 'ai': 'AI foundations', 'own': 'My topic'};

const _dsa = [
  'Big-O and array basics', 'Two pointers', 'Sliding window', 'Prefix sums', 'Hash maps and sets', 'String problems',
  'Binary search', 'Binary search on the answer', 'Linked lists', 'Fast and slow pointers', 'Stacks', 'Monotonic stack',
  'Recursion', 'Backtracking', 'Tree traversals', 'Binary search trees', 'Heaps and top-K', 'Intervals and greedy',
  'Graphs: BFS and DFS', 'Topological sort', 'Shortest paths', 'Union-find and tries', 'Dynamic programming in 1D', 'Dynamic programming in 2D',
];
const _design = [
  'How a request travels: DNS, HTTP, load balancers', 'Estimating traffic and storage', 'SQL databases, indexes and transactions',
  'NoSQL choices and trade-offs', 'Caching', 'Replication and sharding', 'Consistency and the CAP theorem', 'Queues and event-driven design',
  'API design, rate limits and idempotency', 'Design a URL shortener', 'Design a chat app', 'Design a news feed',
];
const _cloud = [
  'Linux and shell essentials', 'Networking: IPs, ports, subnets', 'Git workflows and CI basics', 'Docker images and containers',
  'Cloud compute and storage', 'Identity, roles and least privilege', 'Virtual networks and load balancing', 'CI/CD pipelines',
  'Infrastructure as code with Terraform', 'Kubernetes: pods, services, deployments', 'Logs, metrics and alerts', 'Serverless, cost and reliability',
];
const _ai = [
  'Linear algebra and probability refresher', 'Training, validation and overfitting', 'Linear and logistic regression',
  'Decision trees and measuring models', 'Neural networks and backpropagation', 'Tokens and embeddings', 'Attention and transformers',
  'How language models are trained', 'Prompting and structured output', 'Retrieval-augmented generation', 'Tool use and agents', 'Evaluating and shipping AI features',
];

/// The suggested topics for week [n], counting from 0. After 12 weeks it starts again as revision.
List<Json> suggestedWeek(int n) {
  final i = n % 12;
  Json topic(int day, String track, String title) => {'t': title, 'k': track, 'w': day, 'd': false};
  return [
    topic(1, 'dsa', _dsa[i * 2]),
    topic(2, 'design', _design[i]),
    topic(3, 'dsa', _dsa[i * 2 + 1]),
    topic(4, 'cloud', _cloud[i]),
    topic(5, 'ai', _ai[i]),
    topic(6, 'dsa', 'Practice: 3 problems on this week\'s DSA topics'),
    topic(7, 'design', 'Review: write what you learned in your own words'),
  ];
}
