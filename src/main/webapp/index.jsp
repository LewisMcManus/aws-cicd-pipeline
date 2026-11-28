<%@ page import="java.net.InetAddress" %>
<%@ page import="java.time.LocalDateTime" %>
<%@ page import="java.util.concurrent.atomic.AtomicInteger" %>

<%! 
    private static AtomicInteger counter = new AtomicInteger(0);
%>

<%
    String hostname = InetAddress.getLocalHost().getHostName();
    String ip = InetAddress.getLocalHost().getHostAddress();
    String time = LocalDateTime.now().toString();
    int requestCount = counter.incrementAndGet();
%>

<!DOCTYPE html>
<html>
<head>
    <title>Dashboard - CloudOps</title>

    <!-- ✅ CORRECT LINKS -->
    <link rel="stylesheet" href="css/styles.css">
    <script src="js/script.js" defer></script>
</head>

<body>

<!-- NAVBAR -->
<nav class="navbar">
    <div class="nav-container">
        <div class="logo">CloudOps</div>

        <div class="nav-links">
            <a href="index.jsp">Home</a>
            <a href="dashboard.jsp">Dashboard</a>
            <a href="#stats">System</a>
        </div>
    </div>
</nav>

<!-- HERO -->
<section class="hero">
    <h1>System Dashboard</h1>
    <p>Live system data across load balanced instances</p>
</section>

<!-- SYSTEM INFO -->
<section id="stats" class="section">

    <h2>Instance Information</h2>

    <div class="grid">

        <div class="card">
            <h3>Hostname</h3>
            <p><%= hostname %></p>
        </div>

        <div class="card">
            <h3>IP Address</h3>
            <p><%= ip %></p>
        </div>

        <div class="card">
            <h3>Request Count</h3>
            <p><%= requestCount %></p>
        </div>

        <div class="card">
            <h3>Timestamp</h3>
            <p><%= time %></p>
        </div>

        <div class="card">
            <h3>Status</h3>
            <p style="color: #22c55e;">Operational</p>
        </div>

    </div>

</section>

<!-- LOAD BALANCING EXPLAINER -->
<section class="section alt">
    <h2>Load Balancing</h2>
    <p>
        Refresh this page multiple times to observe requests being distributed
        across different EC2 instances behind the Application Load Balancer.
    </p>
</section>

<!-- FOOTER -->
<footer>
    <p>© 2026 Lewis McManus | DevOps Dashboard</p>
</footer>

</body>
</html>