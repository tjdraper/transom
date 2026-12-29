//go:build !windows

// A sample of Go, for the tests.
package shapes

import (
	"errors"
	"fmt"
	m "math"
	_ "strings"
)

/* Orders are priced in cents.
   Nothing here is real. */

const MaxItems = 0x40
const ratio, mask = 1.5e-3, 0b1010_1111

type Status uint8

const (
	Pending Status = iota + 1
	Shipped
)

var ErrEmpty = errors.New("order is empty\n")

type Shape interface {
	fmt.Stringer
	Area() float64
}

type Number interface{ ~int | ~float64 }

type Circle struct {
	Radius float64 `json:"radius,omitempty"`
	tags   map[string]*[]byte
}

type Stack[T any] struct{ items []T }

type Alias = Stack[int]

func (c *Circle) Area() float64 { return m.Pi * c.Radius * c.Radius }

func Sum[T Number](values ...T) (total T) {
	for _, v := range values {
		total += v
	}
	return
}

func worker(id int, jobs <-chan int, done chan<- struct{}) {
	defer close(done)
	for {
		select {
		case job, ok := <-jobs:
			if !ok {
				return
			}
			fmt.Printf("worker %d: %v %c\t\u00e9", id, job, 'x')
		default:
			continue
		}
	}
}

func main() {
	jobs, done := make(chan int, MaxItems), make(chan struct{})
	go worker(1, jobs, done)
	circle := &Circle{Radius: 2.5, tags: nil}
	sizes := [...]int{1, 2, 3}
	prices := map[string]float64{"tea": 3_000.50, "cake": imag(4i) + 1}
	double := func(n int) int { return n << 1 &^ 1 }
	// language=SQL
	query := `select id, total from orders where total > 10`
	var shape Shape
	switch s := any(circle).(type) {
	case Shape:
		shape = s
	case nil:
		panic(ErrEmpty)
	}
outer:
	for i := 0; i < len(sizes); i++ {
		switch {
		case i == 1 && true || false:
			fallthrough
		case sizes[i:] != nil:
			break outer
		}
		goto end
	}
end:
	jobs <- double(Sum[int](sizes[:2]...))
	close(jobs)
	<-done
	fmt.Println(shape.Area(), prices, query, float64(MaxItems))
}
