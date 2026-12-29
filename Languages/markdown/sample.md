---
title: Orders and shapes
draft: false
tags: [sample, shapes]
---
<!-- A sample of Markdown, for the tests. -->

A short introduction, before the first heading.

# Orders and *shapes* with `code`

An order holds **lines**, each with a _shape_, a ***quantity***, and a
~~price~~ total. Escapes \* and \_ stay as typed, &amp; and &#169; too.  
This line follows a hard break\
and so does this one.

## Lists ##

- Circle
- Square
  - Small, at **4.25**
  - Large
    1. First
    2) Second
+ Triangle
* [x] Draw it
* [ ] Ship it

10. A step with code:

    ```ts
    const total: number = lines.reduce((sum, line) => sum + line.price, 0);
    ```

> A quote with *emphasis*, over
> two lines.
>
> > A nested one, with a list:
> > - `item`
>
> ```php
> <?php
> echo "Total: {$order->total}\n";
> ```

### Tables

| Shape    | Sides | Price |
| :------- | ----: | :---: |
| Circle   |     0 | `4.2` |
| **Square** |   4 | [9](prices.md) |

### Links and images

An [inline link](https://example.com/orders "All orders"), a [full
reference][docs], a [collapsed one][], and a [shortcut].
An image: ![A red circle](images/circle.png).
Autolinks: <https://example.com> and <orders@example.com>.
A claim with a footnote.[^1]

[docs]: https://example.com/docs "The documentation"
[collapsed one]: <https://example.com/collapsed>
[shortcut]: ./shortcut.md

[^1]: The footnote's text.

Setext heading, level one
=========================

Setext with a <kbd>Ctrl</kbd> key
---------------------------------

```js title=cart.js
export function add(cart, item) {
    return [...cart, item]; // a new array
}
```

~~~yaml
name: build
retries: 3
~~~

```json
{"paid": true, "total": 118.5}
```

````markdown
```sh
echo "a fence inside a fence"
```
````

```
A block with no language.
```

    An indented block,
    over two lines.

***

<details>
  <summary>More &amp; more</summary>
  <p class="note">Some HTML.</p>
  <script>
    document.title = "Orders";
  </script>
</details>

#### Last
