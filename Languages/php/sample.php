<?php
/**
 * A sample of PHP, for the tests.
 *
 * @param string $name
 */

declare(strict_types=1);

namespace App\Http\Orders;

use App\Models\Order;
use App\Support\{Clock, Money as Cash};
use function App\Support\tap;
use const App\Support\LIMIT;

# An old style of comment
#[Route('/orders', methods: ['GET'])]
final class OrderController extends Controller implements \Countable, HasName
{
    use Loggable;

    public const int MAX = 0xFF_00;
    private static ?self $shared = null;
    protected array $cache = ['one' => 1, 'two' => 2.5e3];

    public function __construct(
        private readonly Clock $clock,
        protected int|string $id = PHP_INT_MAX,
    ) {
        parent::__construct();
    }

    public function show(Order $order, bool ...$flags): ?string
    {
        // Every kind of string
        $plain = 'It\'s ' . $order->name;
        $rich = "Hello, {$order->customer->name}\n and $plain[0] or $order->id";
        $items = array_map(fn (int $n): int => $n ** 2, [1, 2, 3]);
        $total = $this->total($order)?->rounded(precision: 2) ?? self::MAX;

        foreach ($items as $key => $item) {
            if ($item instanceof Order && !$flags || $key <=> 3) {
                continue;
            }
            Cash::from($item)::$instances++;
        }

        return match (true) {
            $total > 10, $total === null => null,
            default => throw new \RuntimeException("Too low: {$total}"),
        };
    }

    public function find(int $id): array
    {
        $sql = <<<SQL
            SELECT id, name FROM orders WHERE id = {$id} AND state = 'open'
            SQL;
        $other = $this->db->select(/** @lang SQL */ 'SELECT count(*) FROM orders');
        // language=SQL
        $third = "UPDATE orders SET total = 1 WHERE id = $id";

        return [$sql, $other, $third, __CLASS__, static::class, Order::class, (int) $id];
    }
}

enum Suit: string
{
    case Hearts = 'H';
    case Spades = 'S';

    public static function first(): self
    {
        return self::Hearts;
    }
}

abstract class Shape { abstract protected function area(): float; }

$html = <<<'HTML'
    <p class="note">Never <b>read</b></p>
    HTML;
?>
<!DOCTYPE html>
<html lang="en">
<head>
    <style>
        .order { color: #c96442; }
    </style>
</head>
<body class="<?= $class ?> wide" data-id="<?php echo $id; ?>">
    <?php if ($orders): ?>
        <h1 title="All"><?= htmlspecialchars($title) ?></h1>
    <?php else: ?>
        <p>None &amp; nothing</p>
    <?php endif ?>
    <script>
        const total = <?= json_encode($total) ?>;
        console.log(`Total: ${total}`);
    </script>
</body>
</html>
