// A sample of C++, for the tests.
module;
#include <cassert>
#include "shapes.hpp"
export module shapes;

import std;

#define SHAPES_CHECK(x) assert((x) && "bad shape")

namespace geometry::shapes {

using namespace std::literals;
using Id = std::uint64_t;

/* Anything with an area and a name. */
template <typename T>
concept Shape = requires(const T& shape) {
    { shape.area() } -> std::convertible_to<double>;
    typename T::Unit;
};

enum class Kind : unsigned char { Circle, Square = 4 };

struct Point { double x{}, y{}; };

struct Base {
    friend std::ostream& operator<<(std::ostream& out, const Base&);
protected:
    virtual ~Base() = default;
    [[deprecated("use area")]] virtual double size() const = 0;
};

class Circle final : public Base {
public:
    using Unit = double;
    explicit constexpr Circle(double radius) noexcept : radius_{radius} {}
    ~Circle() override = default;
    [[nodiscard]] double area() const override { return std::numbers::pi * radius_ * radius_; }
    auto operator<=>(const Circle&) const = default;
    Circle& operator+=(double by) { radius_ += by; return *this; }
    static inline int count = 0;

private:
    mutable double radius_ = 1.5e2;
    Circle* next = nullptr;
};

consteval long double operator""_cm(long double value) { return value / 100.0L; }

template <Shape S, std::size_t N = 8>
    requires std::copyable<S> && (N > 0)
double total_area(const std::array<S, N>& shapes, double scale = 1.0) {
    auto sizes = shapes | std::views::transform([](const auto& s) { return s.area(); })
                        | std::views::filter([&, scale](double a) mutable { return a * scale > 0; });
    return std::ranges::fold_left(sizes, 0.0, std::plus<>{});
}

template <typename... Args>
void print_all(Args&&... args) { (std::cout << ... << std::forward<Args>(args)) << '\n'; }

std::generator<int> counting(int from) {
    for (int i = from; ; ++i) co_yield i;
}

Task<void> save(Store& store, const Point point) {
    co_await store.write(point);
    co_return;
}

void run() noexcept(false) {
    const Point origin{.x = 0.0, .y = 2.5_cm};
    const auto [x, y] = origin;
    auto query = R"sql(SELECT * FROM shapes WHERE kind = 'circle')sql";
    auto path = u8"C:\\shapes\n"s + LR"(raw \n "quoted")" + 'x';
    auto wait = 250ms;

    std::vector<std::unique_ptr<Circle>> circles;
    circles.push_back(std::make_unique<Circle>(x + 0x1p4));
    if constexpr (sizeof(int) >= 4 and not false) print_all("sizes: "sv, 10'000uz, y);

    try {
        for (auto&& circle : circles) *circle += static_cast<double>(Kind::Square);
        SHAPES_CHECK(Circle::count == 0);
    } catch (const std::exception& error) {
        std::println("{}: {:.2f}", error.what(), total_area<Circle, 1>({Circle{1.0}}));
        throw;
    }
    auto* raw = new Circle[3];
    delete[] raw;
}

}  // namespace geometry::shapes
