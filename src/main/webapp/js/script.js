// Smooth scroll
function scrollToSection(id) {
    document.getElementById(id).scrollIntoView({
        behavior: 'smooth'
    });
}

// Scroll reveal animations
const elements = document.querySelectorAll('.section');

window.addEventListener('scroll', () => {
    elements.forEach(el => {
        const position = el.getBoundingClientRect().top;
        const windowHeight = window.innerHeight;

        if (position < windowHeight - 100) {
            el.classList.add('visible');
        }
    });
});

// Navbar background change on scroll
window.addEventListener("scroll", function() {
    const navbar = document.querySelector(".navbar");

    if (window.scrollY > 50) {
        navbar.style.background = "rgba(2, 6, 23, 0.95)";
    } else {
        navbar.style.background = "rgba(2, 6, 23, 0.7)";
    }
});