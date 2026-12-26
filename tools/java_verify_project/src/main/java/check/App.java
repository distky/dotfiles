package check;

import lombok.Data;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@SpringBootApplication
@RestController
public class App {
	@Data
	static class Greeting {
		private String text = "hello";
	}

	@GetMapping("/hello")
	String hello() {
		return new Greeting().getText();
	}

	public static void main(String[] args) {
		SpringApplication.run(App.class, args);
	}
}
