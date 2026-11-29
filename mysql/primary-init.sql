SET NAMES utf8mb4;
-- Executado só na primeira subida do PRIMÁRIO
CREATE DATABASE IF NOT EXISTS academico CHARACTER SET utf8mb4;
USE academico;

CREATE TABLE cursos (
  id INT PRIMARY KEY AUTO_INCREMENT,
  nome VARCHAR(120) NOT NULL,
  modalidade ENUM('Presencial','EaD','Híbrido') NOT NULL,
  vagas INT NOT NULL
);

CREATE TABLE matriculas (
  id BIGINT PRIMARY KEY AUTO_INCREMENT,
  aluno VARCHAR(120) NOT NULL,
  curso_id INT NOT NULL,
  criado_em TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
  FOREIGN KEY (curso_id) REFERENCES cursos(id)
);

INSERT INTO cursos (nome, modalidade, vagas) VALUES
 ('Sistemas de Informação', 'Presencial', 60),
 ('Ciência da Computação', 'Presencial', 50),
 ('Análise e Desenvolvimento de Sistemas', 'EaD', 1500),
 ('Gestão da Tecnologia da Informação', 'EaD', 1200),
 ('Engenharia de Software', 'Híbrido', 200);

-- Usuários com privilégio mínimo
CREATE USER 'app'@'%' IDENTIFIED BY 'app123';
GRANT SELECT, INSERT, UPDATE ON academico.* TO 'app'@'%';

CREATE USER 'repl'@'%' IDENTIFIED BY 'repl123';
GRANT REPLICATION SLAVE ON *.* TO 'repl'@'%';

CREATE USER 'backup'@'%' IDENTIFIED BY 'backup123';
GRANT SELECT, SHOW VIEW, TRIGGER, LOCK TABLES, EVENT, PROCESS, RELOAD, REPLICATION CLIENT ON *.* TO 'backup'@'%';

CREATE USER 'exporter'@'%' IDENTIFIED BY 'exporter123' WITH MAX_USER_CONNECTIONS 3;
GRANT PROCESS, REPLICATION CLIENT, SELECT ON *.* TO 'exporter'@'%';
